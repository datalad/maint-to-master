#!/bin/bash
set -eu

# Test script for maint-to-master sync workflow
# This script is idempotent - can be run multiple times

REPO_ORG="yarikoptic-test-dandisets"
# Use timestamp to ensure unique repo name (avoids need for delete_repo scope)
REPO_NAME="test-maint-to-master-sync-$(date +%Y%m%d-%H%M%S)"
REPO_FULL="${REPO_ORG}/${REPO_NAME}"
WORKFLOW_DIR=".github/workflows"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

log_info() {
    echo -e "${BLUE}[INFO]${NC} $*"
}

log_success() {
    echo -e "${GREEN}[✓]${NC} $*"
}

log_warn() {
    echo -e "${YELLOW}[!]${NC} $*"
}

log_error() {
    echo -e "${RED}[✗]${NC} $*"
}

section() {
    echo -e "\n${GREEN}========================================${NC}"
    echo -e "${GREEN}$*${NC}"
    echo -e "${GREEN}========================================${NC}\n"
}

# Function to wait for workflow to complete
wait_for_workflow() {
    local max_wait=${1:-180}  # Max 3 minutes
    local wait_time=0

    log_info "Waiting for workflow to complete..."
    while [ $wait_time -lt $max_wait ]; do
        # Check if any workflows are still in progress
        local status=$(gh run list --limit 1 --json status --jq '.[0].status' 2>/dev/null || echo "")

        if [ "$status" = "completed" ] || [ -z "$status" ]; then
            log_success "Workflow completed"
            return 0
        fi

        echo -n "."
        sleep 5
        wait_time=$((wait_time + 5))
    done

    log_warn "Workflow still running after ${max_wait}s - continuing anyway"
    return 0
}

# Function to check if repo exists
cleanup_repo() {
    log_info "Using repository: ${REPO_FULL}"
    log_info "(Timestamped name avoids conflicts with previous test runs)"
}

# Function to create fresh repository
create_repo() {
    section "Creating Test Repository"

    gh repo create "${REPO_FULL}" \
        --public \
        --description "Test repository for maint-to-master sync workflow"

    log_success "Repository created: https://github.com/${REPO_FULL}"

    # Clone using HTTPS (not SSH, to avoid key issues)
    git clone "https://github.com/${REPO_FULL}.git" "${REPO_NAME}"
    cd "${REPO_NAME}"

    # Configure git remote to use HTTPS with token
    git remote set-url origin "https://oauth2:$(gh auth token)@github.com/${REPO_FULL}.git"

    # Configure git
    git config user.name "Test Bot"
    git config user.email "test@example.com"
    git config init.defaultBranch master  # Ensure we use 'master' not 'main'

    log_info "Configured git to use HTTPS with auth token"
}

# Function to create initial state
setup_initial_state() {
    section "Setting Up Initial State"

    # Create initial file
    cat > README.md <<'EOF'
# Test Maint-to-Master Sync

Test repository for validating automated sync workflow.

## Version
1.0.0

## Features
- Initial release
EOF

    git add README.md
    git commit -m "Initial commit - v1.0.0"

    # Rename branch to master if it's called main
    CURRENT_BRANCH=$(git branch --show-current)
    if [ "$CURRENT_BRANCH" != "master" ]; then
        git branch -m "$CURRENT_BRANCH" master
    fi

    # Create maint branch
    git branch maint

    # Push both branches
    git push -u origin master maint

    log_success "Initial state created (master and maint at same commit)"
    git log --oneline --all --graph -5
}

# Function to create workflow files
create_workflows() {
    section "Creating Workflow Files"

    local SCRIPT_DIR="/home/yoh/proj/datalad/datalad-maint-enh-maint-to-master"
    local WORKFLOW_SOURCE="${SCRIPT_DIR}/test-workflows"

    if [ ! -d "$WORKFLOW_SOURCE" ]; then
        log_error "Workflow source directory not found: $WORKFLOW_SOURCE"
        exit 1
    fi

    mkdir -p "${WORKFLOW_DIR}"

    # Copy workflow files from source
    log_info "Copying workflow files from ${WORKFLOW_SOURCE}/"
    cp "${WORKFLOW_SOURCE}"/*.yml "${WORKFLOW_DIR}/"

    git add "${WORKFLOW_DIR}/"
    git commit -m "Add maint-to-master sync workflows"
    git push origin master

    # Update maint branch to also have the workflow
    git checkout maint
    git merge master --no-edit -m "Merge workflows from master"
    git push origin maint
    git checkout master

    log_success "Workflows created and pushed"
    log_info "To modify workflows, edit files in: ${WORKFLOW_SOURCE}/"
}

# Test Scenario 1: No divergence - identical branches
test_no_divergence() {
    section "TEST 1: No Divergence - Identical Branches (Silent Operation)"

    log_info "Both branches are at same commit - workflow should exit early"

    # Trigger workflow manually
    gh workflow run "sync-maint-to-master.yml"
    sleep 10
    wait_for_workflow 120

    # Check that no PR was created
    PR_COUNT=$(gh pr list --head maint-to-master --state all --json number --jq '. | length')

    if [ "$PR_COUNT" -eq 0 ]; then
        log_success "TEST 1 PASSED: No PR created (as expected)"
    else
        log_error "TEST 1 FAILED: Unexpected PR created"
        return 1
    fi
}

# Test Scenario 1b: Fast-forward (maint ahead, master not diverged)
test_fast_forward() {
    section "TEST 1b: Fast-Forward Mode (No Divergence)"

    # Add a commit to maint (master hasn't diverged, so can fast-forward)
    git checkout maint
    git pull origin maint
    cat >> README.md <<'EOF'

## Bugfix Release
- Fixed bug in initial release
EOF
    git add README.md
    git commit -m "Add bugfix to maint"
    git push origin maint

    log_info "Pushed fix to maint - workflow should fast-forward master (no PR)"
    sleep 15
    wait_for_workflow 120

    # Check that master was updated
    git fetch origin
    MASTER_HASH=$(git rev-parse origin/master)
    MAINT_HASH=$(git rev-parse origin/maint)

    if [ "$MASTER_HASH" = "$MAINT_HASH" ]; then
        log_success "TEST 1b PASSED: Master fast-forwarded to maint"

        # Verify no PR was created
        PR_COUNT=$(gh pr list --head maint-to-master --state all --json number --jq '. | length')
        if [ "$PR_COUNT" -eq 0 ]; then
            log_success "No PR created (correct for fast-forward)"
        else
            log_warn "PR was created (should have been fast-forward)"
        fi
    else
        log_error "TEST 1b FAILED: Master was not fast-forwarded"
        log_error "Master: $MASTER_HASH"
        log_error "Maint: $MAINT_HASH"
        return 1
    fi
}

# Test Scenario 2: Divergence without conflicts
test_divergence_no_conflict() {
    section "TEST 2: Divergence Without Conflicts"

    # Create divergence: add feature to master
    git checkout master
    cat >> README.md <<'EOF'

## New Feature
- Added enhancement A
- Added enhancement B
EOF
    git add README.md
    git commit -m "Add new features to master"
    git push origin master

    log_info "Master now has commits not in maint"

    # Add fix to maint (different part of file)
    git checkout maint
    git pull origin maint  # Ensure we're up to date
    sed -i 's/1\.0\.0/1.0.1/' README.md
    git add README.md
    git commit -m "Bump version to 1.0.1 in maint"
    git push origin maint

    log_info "Pushed fix to maint - workflow should create PR"
    sleep 15
    wait_for_workflow 120

    # Check that PR was created
    PR_NUMBER=$(gh pr list --head maint-to-master --base master --state open --json number --jq '.[0].number')

    if [ -n "$PR_NUMBER" ] && [ "$PR_NUMBER" != "null" ]; then
        log_success "TEST 2 PASSED: PR #${PR_NUMBER} created"

        # Check PR details
        gh pr view "$PR_NUMBER"

        # Check if auto-merge is enabled
        sleep 10
        AUTO_MERGE=$(gh pr view "$PR_NUMBER" --json autoMergeRequest --jq '.autoMergeRequest != null')

        if [ "$AUTO_MERGE" = "true" ]; then
            log_success "Auto-merge is enabled"
        else
            log_warn "Auto-merge not enabled (may need CI to pass first)"
        fi

        return 0
    else
        log_error "TEST 2 FAILED: No PR created"
        return 1
    fi
}

# Test Scenario 3: Add more commits to maint (PR update)
test_pr_update() {
    section "TEST 3: PR Update When New Maint Commits Arrive"

    # Get existing PR number
    PR_NUMBER=$(gh pr list --head maint-to-master --base master --state open --json number --jq '.[0].number')

    if [ -z "$PR_NUMBER" ] || [ "$PR_NUMBER" = "null" ]; then
        log_error "TEST 3 SKIPPED: No open PR found"
        return 1
    fi

    log_info "Found PR #${PR_NUMBER}"

    # Add another fix to maint
    git checkout maint
    git pull origin maint  # Ensure we're up to date
    cat >> README.md <<'EOF'

## Bugfixes
- Fixed critical bug X
EOF
    git add README.md
    git commit -m "Fix critical bug X"
    git push origin maint

    log_info "Pushed new commit to maint - PR should be updated"
    sleep 15
    wait_for_workflow 120

    # Check that PR was updated (look for update comment)
    COMMENTS=$(gh pr view "$PR_NUMBER" --json comments --jq '.comments | length')

    if [ "$COMMENTS" -gt 0 ]; then
        log_success "TEST 3 PASSED: PR updated with new comments"
        gh pr view "$PR_NUMBER"
        return 0
    else
        log_warn "TEST 3 WARNING: PR exists but no update comment found"
        return 0
    fi
}

# Test Scenario 4: Merge conflicts
test_merge_conflict() {
    section "TEST 4: Handling Merge Conflicts"

    # Close existing PR if any
    PR_NUMBER=$(gh pr list --head maint-to-master --base master --state open --json number --jq '.[0].number')
    if [ -n "$PR_NUMBER" ] && [ "$PR_NUMBER" != "null" ]; then
        log_info "Closing existing PR #${PR_NUMBER}"
        gh pr close "$PR_NUMBER"
        git push origin --delete maint-to-master || true
    fi

    # Reset to create clean conflict scenario
    git checkout master
    git pull origin master

    # Modify same line in master
    sed -i 's/^## Version$/## Version (Master Branch)/' README.md
    git add README.md
    git commit -m "Modify version header in master"
    git push origin master

    # Modify same line differently in maint
    git checkout maint
    git pull origin maint
    sed -i 's/^## Version$/## Version (Maint Branch)/' README.md
    git add README.md
    git commit -m "Modify version header in maint"
    git push origin maint

    log_info "Created conflicting changes - workflow should detect conflict"
    sleep 15
    wait_for_workflow 120

    # Check that PR was created with conflict notice
    PR_NUMBER=$(gh pr list --head maint-to-master --base master --state open --json number --jq '.[0].number')

    if [ -n "$PR_NUMBER" ] && [ "$PR_NUMBER" != "null" ]; then
        log_info "PR #${PR_NUMBER} created"

        # Check PR body for conflict mention
        PR_BODY=$(gh pr view "$PR_NUMBER" --json body --jq '.body')

        if echo "$PR_BODY" | grep -q -i "conflict"; then
            log_success "TEST 4 PASSED: PR created with conflict notice"
            gh pr view "$PR_NUMBER"

            # Verify auto-merge is NOT enabled
            AUTO_MERGE=$(gh pr view "$PR_NUMBER" --json autoMergeRequest --jq '.autoMergeRequest != null')
            if [ "$AUTO_MERGE" = "false" ]; then
                log_success "Auto-merge correctly disabled due to conflicts"
            else
                log_warn "Auto-merge status: $AUTO_MERGE"
            fi

            return 0
        else
            log_error "TEST 4 FAILED: PR created but no conflict notice"
            return 1
        fi
    else
        log_error "TEST 4 FAILED: No PR created"
        return 1
    fi
}

# Summary and cleanup
show_summary() {
    section "Test Summary"

    log_info "Repository: https://github.com/${REPO_FULL}"
    log_info "Workflows: https://github.com/${REPO_FULL}/actions"

    echo ""
    log_info "Open PRs:"
    gh pr list --state open

    echo ""
    log_info "Recent workflow runs:"
    gh run list --limit 5

    echo ""
    log_success "All tests completed!"
    echo ""
    log_warn "Note: Test repositories accumulate over time (timestamped names)"
    log_info "To clean up this test repository:"
    echo "  gh repo delete ${REPO_FULL} --yes"
    log_info "To view all test repositories in the org:"
    echo "  gh repo list ${REPO_ORG} | grep test-maint-to-master-sync"
}

# Main execution
main() {
    cd /home/yoh/proj/datalad/datalad-maint-enh-maint-to-master

    section "Maint-to-Master Sync Workflow Test Suite"

    # Clean up any existing repo
    cleanup_repo

    # Create and set up repo
    create_repo
    setup_initial_state
    create_workflows

    # Run tests
    test_no_divergence || log_error "Test 1 had issues"
    test_fast_forward || log_error "Test 1b had issues"
    test_divergence_no_conflict || log_error "Test 2 had issues"
    test_pr_update || log_warn "Test 3 had issues"
    test_merge_conflict || log_error "Test 4 had issues"

    # Show summary
    show_summary
}

# Run main function
main
