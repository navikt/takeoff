import { spawnSync } from 'node:child_process'
import { readFileSync } from 'node:fs'
import { createInterface } from 'node:readline/promises'
import { pathToFileURL } from 'node:url'

const REPO = 'repos/navikt/flight-takeoff'
const desired = JSON.parse(readFileSync(new URL('./desired-settings.json', import.meta.url), 'utf8'))
const usage = `Usage: node scripts/github-settings/index.mjs <show|check|apply>

Requirements: Node.js 26 LTS (recommended), GitHub CLI (gh), and repository admin access.
Sign in with gh auth login. No npm packages to install.

This tool only manages navikt/flight-takeoff.
  show   Show the current values of the managed settings.
  check  Compare against desired-settings.json without making changes.
  apply  Preview changes, ask for confirmation, and verify the result.

Teams, CODEOWNERS, and other rulesets are left unchanged.`

function github(path, { method = 'GET', body, paginate = false, allow404 = false } = {}) {
    const args = ['api', '--hostname', 'github.com', '--method', method, path]
    if (paginate) args.push('--paginate', '--slurp')
    if (body !== undefined) args.push('--input', '-')
    const result = spawnSync('gh', args, {
        encoding: 'utf8',
        input: body === undefined ? undefined : JSON.stringify(body),
    })
    if (result.error?.code === 'ENOENT') throw new Error('GitHub CLI (gh) was not found. Install it and run gh auth login.')
    if (result.error) throw result.error
    if (result.status !== 0) {
        if (allow404 && /\(HTTP 404\)/.test(result.stderr)) return null
        throw new Error(`${method} ${path}: ${result.stderr.trim()}`)
    }
    return result.stdout.trim() ? JSON.parse(result.stdout) : undefined
}

function sortedCopy(value) {
    if (Array.isArray(value)) {
        return value.map(sortedCopy).sort((a, b) => JSON.stringify(a).localeCompare(JSON.stringify(b)))
    }
    if (value !== null && typeof value === 'object') {
        return Object.fromEntries(Object.keys(value).sort().map((key) => [key, sortedCopy(value[key])]))
    }
    return value
}

function equal(a, b) {
    return JSON.stringify(sortedCopy(a)) === JSON.stringify(sortedCopy(b))
}

function displayValue(value) {
    if (value === undefined) return '(not set)'
    if (Array.isArray(value)) return value.length ? value.map(displayValue).join(', ') : '(none)'
    if (value !== null && typeof value === 'object') {
        return Object.entries(value).map(([key, entry]) => `${key}: ${displayValue(entry)}`).join(', ')
    }
    return String(value)
}

function describeChanges(before, after, prefix = '') {
    return Object.entries({ ...before, ...after }).flatMap(([key]) => {
        const previous = before[key]
        const next = after[key]
        if (equal(previous, next)) return []
        const path = `${prefix}${key}`
        const isRecord = (value) => value !== null && typeof value === 'object' && !Array.isArray(value)
        if ([previous, next].every((value) => value === undefined || isRecord(value))) {
            return describeChanges(previous ?? {}, next ?? {}, `${path}.`)
        }
        return [`  ${path}: ${displayValue(previous)} -> ${displayValue(next)}`]
    })
}

function rulesetForPreview({ rules = [], ...metadata }) {
    return {
        ...metadata,
        rules: Object.fromEntries(rules.map(({ type, parameters }) => [type, parameters ?? 'enabled'])),
    }
}

function desiredRuleset(current) {
    const currentPullRequest = current?.rules?.find(({ type }) => type === 'pull_request')
    if (!currentPullRequest?.parameters) return desired.ruleset

    return {
        ...desired.ruleset,
        rules: desired.ruleset.rules.map((rule) => rule.type === 'pull_request'
            ? { ...rule, parameters: { ...currentPullRequest.parameters, ...rule.parameters } }
            : rule),
    }
}

function readSettings(api) {
    const repo = api(REPO)
    if (!repo.permissions?.admin) throw new Error('Admin access is required to read all settings.')
    const rulesetSummary = api(`${REPO}/rulesets?includes_parents=false&per_page=100`, { paginate: true })
        .flat()
        .find(({ name, source_type }) => name === desired.ruleset.name && source_type === 'Repository')
    const ruleset = rulesetSummary ? api(`${REPO}/rulesets/${rulesetSummary.id}`) : null
    const securityUpdates = repo.security_and_analysis?.dependabot_security_updates?.status
    if (!['enabled', 'disabled'].includes(securityUpdates)) {
        throw new Error('Could not read the status of Dependabot security updates.')
    }

    return {
        archived: repo.archived,
        defaultBranch: repo.default_branch,
        rulesetId: rulesetSummary?.id,
        settings: {
            repo: Object.fromEntries(Object.keys(desired.repo).map((key) => [key, repo[key]])),
            ruleset: ruleset && Object.fromEntries(Object.keys(desired.ruleset).map((key) => [key, ruleset[key]])),
            dependabot: {
                vulnerability_alerts: api(`${REPO}/vulnerability-alerts`, { allow404: true }) !== null,
                automated_security_fixes: securityUpdates === 'enabled',
            },
        },
    }
}

function planChanges({ archived, defaultBranch, rulesetId, settings }) {
    if (archived) throw new Error('The repository is archived and cannot be changed.')
    if (!desired.ruleset.conditions.ref_name.include.includes(`refs/heads/${defaultBranch}`)) {
        throw new Error(`The configured ruleset does not cover the default branch (${defaultBranch}).`)
    }
    const operations = []
    const changes = Object.fromEntries(
        Object.entries(desired.repo).filter(([key, value]) => settings.repo[key] !== value),
    )
    if (Object.keys(changes).length > 0) {
        operations.push({
            path: REPO,
            method: 'PATCH',
            body: changes,
            description: ['Update repository settings:', ...describeChanges(settings.repo, { ...settings.repo, ...changes })].join('\n'),
        })
    }
    const ruleset = desiredRuleset(settings.ruleset)
    if (!equal(ruleset, settings.ruleset)) {
        const heading = `${rulesetId ? 'Update' : 'Create'} ruleset ${ruleset.name}:`
        const checks = ruleset.rules.find(({ type }) => type === 'required_status_checks')
        const details = rulesetId
            ? describeChanges(rulesetForPreview(settings.ruleset), rulesetForPreview(ruleset))
            : [
                  `  Branches: ${displayValue(ruleset.conditions.ref_name.include)}`,
                  `  Rules: ${ruleset.rules.map(({ type }) => type).join(', ')}`,
                  ...(checks ? [`  Required checks: ${checks.parameters.required_status_checks.map(({ context }) => context).join(', ')}`] : []),
                  `  See desired-settings.json for the full configuration.`,
              ]
        operations.push({
            path: rulesetId ? `${REPO}/rulesets/${rulesetId}` : `${REPO}/rulesets`,
            method: rulesetId ? 'PUT' : 'POST',
            body: ruleset,
            description: [heading, ...details].join('\n'),
        })
    }
    for (const [key, endpoint, label] of [
        ['vulnerability_alerts', 'vulnerability-alerts', 'alerts'],
        ['automated_security_fixes', 'automated-security-fixes', 'security updates'],
    ]) {
        if (settings.dependabot[key] === desired.dependabot[key]) continue
        const enable = desired.dependabot[key]
        operations.push({
            path: `${REPO}/${endpoint}`,
            method: enable ? 'PUT' : 'DELETE',
            description: `${enable ? 'Enable' : 'Disable'} Dependabot ${label}`,
        })
    }
    return operations
}

async function confirmChanges() {
    if (!process.stdin.isTTY) throw new Error('Run apply in an interactive terminal to confirm the changes.')
    const rl = createInterface({ input: process.stdin, output: process.stdout })
    try {
        return /^y(es)?$/i.test((await rl.question('Apply these changes? [y/N] ')).trim())
    } finally {
        rl.close()
    }
}

export async function run(args, { api = github, confirm = confirmChanges, print = console.log } = {}) {
    const [command, ...rest] = args
    if (rest.length || !['show', 'check', 'apply'].includes(command)) {
        print(usage)
        return rest.length || ![undefined, '--help', '-h'].includes(command) ? 2 : 0
    }

    const current = readSettings(api)
    if (command === 'show') {
        print(JSON.stringify(current.settings, null, 2))
        return 0
    }
    const operations = planChanges(current)
    if (operations.length === 0) {
        print('navikt/flight-takeoff matches the desired settings.')
        return 0
    }
    for (const { description } of operations) print(description)
    if (command === 'check') return 1
    if (!(await confirm())) {
        print('Cancelled. No changes were made.')
        return 1
    }

    let failed = false
    for (const { path, method, body } of operations) {
        try {
            api(path, { method, body })
        } catch (e) {
            failed = true
            print(e.message)
            break
        }
    }
    return (await run(['check'], { api, print })) || Number(failed)
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
    try {
        process.exitCode = await run(process.argv.slice(2))
    } catch (e) {
        console.error(e.message)
        process.exitCode = 2
    }
}
