import assert from 'node:assert/strict'
import { test } from 'node:test'
import { run } from './index.mjs'

const REPO = 'repos/navikt/flight-takeoff'

function mockGitHub({ admin = true, ruleset = null } = {}) {
    const repo = {
        permissions: { admin },
        default_branch: 'main',
        has_issues: true,
        has_projects: true,
        allow_merge_commit: true,
        allow_squash_merge: true,
        allow_rebase_merge: true,
        allow_auto_merge: false,
        delete_branch_on_merge: true,
        security_and_analysis: { dependabot_security_updates: { status: 'disabled' } },
    }
    let alerts = false
    const changes = []
    function api(path, { method = 'GET', body } = {}) {
        if (method === 'GET') {
            if (path === REPO) return repo
            if (path === `${REPO}/rulesets?includes_parents=false&per_page=100`) {
                return [[{ id: 1, name: 'unrelated-rule', source_type: 'Repository' }], [
                    { id: 2, name: 'flight-takeoff-main', source_type: 'Organization' },
                    ...(ruleset ? [{ id: 3, name: ruleset.name, source_type: 'Repository' }] : []),
                ]]
            }
            if (path === `${REPO}/rulesets/3`) return ruleset
            if (path === `${REPO}/vulnerability-alerts`) return alerts ? undefined : null
        } else {
            changes.push({ path, method, body })
            if (path === REPO) return Object.assign(repo, body)
            if ([`${REPO}/rulesets`, `${REPO}/rulesets/3`].includes(path)) {
                ruleset = structuredClone(body)
                ruleset.rules.reverse()
                return
            }
            if (path === `${REPO}/vulnerability-alerts`) {
                alerts = true
                return
            }
            if (path === `${REPO}/automated-security-fixes`) {
                assert.equal(alerts, true)
                repo.security_and_analysis.dependabot_security_updates.status = 'enabled'
                return
            }
        }
        assert.fail(`Unexpected ${method} ${path}`)
    }
    return { api, changes, print() {} }
}

test('check and cancelled apply do not change GitHub settings', async () => {
    const github = mockGitHub()
    assert.equal(await run(['check'], github), 1)
    assert.equal(await run(['apply'], { ...github, confirm: async () => false }), 1)
    assert.deepEqual(github.changes, [])
})

test('apply creates the main ruleset and verifies the changes without touching other rulesets', async () => {
    const github = mockGitHub()
    assert.equal(await run(['apply'], { ...github, confirm: async () => true }), 0)
    assert.deepEqual(github.changes.map(({ path, method }) => [method, path]), [
        ['PATCH', REPO],
        ['POST', `${REPO}/rulesets`],
        ['PUT', `${REPO}/vulnerability-alerts`],
        ['PUT', `${REPO}/automated-security-fixes`],
    ])
    assert.deepEqual(github.changes[0].body, { has_projects: false, allow_merge_commit: false, allow_auto_merge: true })
    const ruleset = github.changes[1].body
    assert.deepEqual(ruleset.conditions.ref_name.include, ['refs/heads/main'])
    assert.deepEqual(ruleset.rules.map(({ type }) => type), ['deletion', 'non_fast_forward', 'required_linear_history'])
})

test('apply updates only the matching repository ruleset when it already exists', async () => {
    const github = mockGitHub({ ruleset: { name: 'flight-takeoff-main', enforcement: 'disabled' } })
    assert.equal(await run(['apply'], { ...github, confirm: async () => true }), 0)
    assert.deepEqual(github.changes.filter(({ path }) => path.includes('/rulesets')).map(({ method, path }) => [method, path]), [
        ['PUT', `${REPO}/rulesets/3`],
    ])
})

test('apply previews only changed ruleset fields before asking for confirmation', async () => {
    const setup = mockGitHub()
    await run(['apply'], { ...setup, confirm: async () => true })
    const ruleset = structuredClone(setup.changes[1].body)
    ruleset.enforcement = 'disabled'
    const github = mockGitHub({ ruleset })
    const output = []

    await run(['apply'], {
        ...github,
        print: (line) => output.push(line),
        confirm: async () => {
            assert.equal(
                output.find((line) => line.startsWith('Update ruleset')),
                'Update ruleset flight-takeoff-main:\n  enforcement: disabled -> active',
            )
            return false
        },
    })
    assert.deepEqual(github.changes, [])
})

test('apply removes rules that block direct pushes but keeps the remaining protections', async () => {
    const setup = mockGitHub()
    await run(['apply'], { ...setup, confirm: async () => true })
    const ruleset = structuredClone(setup.changes[1].body)
    ruleset.rules.push(
        { type: 'pull_request', parameters: { required_approving_review_count: 0 } },
        { type: 'required_status_checks', parameters: { required_status_checks: [{ context: 'test' }] } },
    )
    const github = mockGitHub({ ruleset })

    assert.equal(await run(['apply'], { ...github, confirm: async () => true }), 0)
    const updatedRules = github.changes.find(({ path }) => path.endsWith('/rulesets/3')).body.rules
    assert.deepEqual(updatedRules.map(({ type }) => type), ['deletion', 'non_fast_forward', 'required_linear_history'])
})

test('apply stops when admin access is missing', async () => {
    const github = mockGitHub({ admin: false })
    await assert.rejects(run(['apply'], github), /Admin access/)
    assert.deepEqual(github.changes, [])
})
