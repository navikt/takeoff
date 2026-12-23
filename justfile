shell_files := "takeoff test/test.sh"

# List available commands.
default:
    @just --list

# Run the takeoff tests.
test:
    ./test/test.sh

# Run ShellCheck.
lint:
    shellcheck {{ shell_files }}

# Format the Bash files.
format:
    shfmt -w -i 4 -ci {{ shell_files }}

# Check formatting without changing files.
format-check:
    shfmt -d -i 4 -ci {{ shell_files }}

# Run the Bash checks without changing files.
check: lint format-check test

# Run the GitHub settings tool tests with mise.
test-settings:
    mise exec -- node --test scripts/github-settings/index.test.mjs

# Run all local checks before committing, without changing files.
pre-commit: check test-settings
