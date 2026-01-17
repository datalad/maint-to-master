# Troubleshooting Guide

## Common Issues

### PR Not Created

**Symptom**: Workflow runs successfully but no PR appears

**Possible Causes**:

1. **Using GITHUB_TOKEN instead of PAT**
   - Error: `GitHub Actions is not permitted to create or approve pull requests`
   - Solution: Add GH_PAT secret (see SETUP.md)

2. **No actual divergence**
   - Workflow exits early because master can be fast-forwarded
   - Check: `git log master..maint` (should show commits)
   - Expected: This is normal behavior

3. **PAT lacks permissions**
   - Error: `403 Permission denied`
   - Solution: Verify PAT has `repo` and `workflow` scopes
   - Check: Token hasn't expired

4. **Organization approval needed** (fine-grained PATs)
   - Go to: https://github.com/organizations/datalad/settings/personal-access-tokens/active
   - Approve the PAT for the organization

### Fast-Forward Not Working

**Symptom**: PR created even though master hasn't diverged

**Diagnosis**:
```bash
# Check if master is ancestor of maint
git fetch origin
git merge-base --is-ancestor origin/master origin/maint && echo "Can fast-forward" || echo "Cannot fast-forward"

# Check if they're at same commit
if [ "$(git rev-parse origin/master)" = "$(git rev-parse origin/maint)" ]; then
  echo "Branches identical"
else
  echo "Branches differ"
fi
```

**Possible Causes**:
1. Master has commits not in maint (expected - should use PR mode)
2. Git history rewritten (force push) - breaks ancestry

**Solution**:
- If master has legitimate commits: PR mode is correct
- If history was rewritten: Manually sync branches

### Auto-Merge Not Working

**Symptom**: PR created but doesn't auto-merge even when CI passes

**Possible Causes**:

1. **Auto-merge not enabled in repository**
   - Go to: Settings → General → Pull Requests
   - Enable "Allow auto-merge"

2. **Branch protection requires reviews**
   - Check: Settings → Branches → master
   - Either: Remove review requirement for bot PRs
   - Or: Manually review and approve PR

3. **Merge conflicts detected**
   - Check PR for conflict warnings
   - Solution: Resolve conflicts on `maint-to-master` branch

4. **CI checks failing**
   - Check workflow logs
   - Fix failing tests
   - Push fix to `maint-to-master` branch

5. **Protected branch rules not configured**
   - Error in logs: `Protected branch rules not configured for this branch`
   - This is expected for test repositories
   - In production with branch protection, auto-merge will work

### Merge Conflicts

**Symptom**: PR shows "has conflicts that must be resolved"

**Resolution Process**:

1. **Check out the sync branch**:
   ```bash
   git fetch origin
   git checkout maint-to-master
   ```

2. **Review conflicts**:
   ```bash
   git status  # Shows conflicted files
   ```

3. **Resolve conflicts**:
   ```bash
   # Edit conflicted files manually
   vim path/to/conflicted/file

   # Or use merge tool
   git mergetool
   ```

4. **Commit resolution**:
   ```bash
   git add .
   git commit -m "Resolve merge conflicts between maint and master"
   git push origin maint-to-master
   ```

5. **Wait for CI**:
   - CI will automatically run
   - PR will auto-merge when tests pass

**Prevention**:
- Keep master and maint in sync frequently
- Avoid editing same files in both branches
- Coordinate feature development

### Workflow Fails with 403 Error

**Symptom**: `remote: Permission to <repo> denied to <user>`

**Possible Causes**:

1. **PAT not configured**
   ```bash
   # Check if secret exists
   gh secret list --repo datalad/datalad
   # Should show GH_PAT
   ```

2. **Workflow still uses GITHUB_TOKEN**
   ```bash
   # Check workflow file
   grep -n "GITHUB_TOKEN" .github/workflows/sync-maint-to-master.yml
   # Should be empty (all should use GH_PAT)
   ```

3. **PAT expired**
   - Generate new PAT
   - Update secret: `gh secret set GH_PAT --repo datalad/datalad`

4. **User lost repository access**
   - Verify PAT owner has write access to repository

### Workflow Not Triggering

**Symptom**: Push to maint doesn't trigger workflow

**Checks**:

1. **Workflow file on maint branch**:
   ```bash
   git checkout maint
   ls .github/workflows/sync-maint-to-master.yml
   # Should exist
   ```

2. **GitHub Actions enabled**:
   - Go to: Settings → Actions → General
   - Ensure Actions are enabled

3. **Branch name correct**:
   ```yaml
   # In workflow file:
   on:
     push:
       branches: [maint]  # Must match exactly
   ```

4. **Workflow permissions**:
   - Go to: Settings → Actions → General → Workflow permissions
   - Ensure "Read and write permissions" is selected

5. **Check recent runs**:
   ```bash
   gh run list --workflow=sync-maint-to-master.yml --repo datalad/datalad
   ```

### Branch maint-to-master Not Deleted After Merge

**Symptom**: Old `maint-to-master` branches accumulate

**Causes**:

1. **Auto-delete not enabled**:
   - Settings → General → Pull Requests
   - Enable "Automatically delete head branches"

2. **Cleanup workflow not deployed**:
   ```bash
   ls .github/workflows/cleanup-sync-branch.yml
   # Should exist on both master and maint
   ```

3. **PR closed without merging**:
   - Cleanup only happens on merge
   - Manually delete: `git push origin --delete maint-to-master`

### Duplicate PRs Created

**Symptom**: Multiple PRs for same sync

**This should not happen** - workflow is designed to be idempotent

**If it does**:
1. Check workflow logs for errors
2. Verify PR detection logic in workflow
3. Close duplicate PRs manually
4. File an issue in datalad/maint-to-master

### Testing Failures

**Symptom**: `test-maint-to-master-workflow.sh` fails

**Common Issues**:

1. **PAT not provided**:
   - Ensure `/home/yoh/proj/datalad/datalad-maint-enh-maint-to-master/secret2` exists
   - Contains valid classic PAT with `repo` and `workflow` scopes

2. **Test repository exists**:
   - Script creates timestamped repo names to avoid conflicts
   - Old test repos can be deleted manually

3. **Insufficient permissions**:
   - PAT must have access to yarikoptic-test-dandisets organization
   - Fine-grained PATs may need organization approval

4. **GitHub API rate limit**:
   - Wait an hour
   - Use authenticated requests

## Debugging Tips

### Check Workflow Logs

```bash
# List recent runs
gh run list --workflow=sync-maint-to-master.yml --repo datalad/datalad --limit 5

# View specific run
gh run view <run-id> --log --repo datalad/datalad

# View just errors
gh run view <run-id> --log --repo datalad/datalad | grep -i error
```

### Verify Git State

```bash
# Check branch positions
git fetch origin
git log --oneline --graph origin/maint origin/master --decorate -10

# Check if fast-forward possible
git merge-base --is-ancestor origin/master origin/maint && echo "FF possible" || echo "Diverged"

# See what would be synced
git log --oneline origin/master..origin/maint
```

### Test PAT Manually

```bash
# Test PAT can access repository
TOKEN="your-pat-here"
curl -H "Authorization: token $TOKEN" \
     https://api.github.com/repos/datalad/datalad | jq '.permissions'

# Should show: push: true, admin: true (or at least push: true)
```

### Simulate Workflow Locally

```bash
# Simulate fast-forward check
git fetch origin
git merge-base --is-ancestor origin/master origin/maint
echo $?  # 0 = can fast-forward, 1 = cannot

# Simulate PR creation (dry run)
gh pr create --base master --head maint-to-master --title "Test" --body "Test" --dry-run
```

## Getting Help

1. **Check workflow runs**: https://github.com/datalad/datalad/actions
2. **Review open PRs**: https://github.com/datalad/datalad/pulls
3. **File an issue**: https://github.com/datalad/maint-to-master/issues
4. **Review documentation**: See docs/ directory

## Emergency: Disable Workflow

If workflow is causing issues:

```bash
# Disable via web UI
# Settings → Actions → General → Disable Actions

# Or rename workflow file
git mv .github/workflows/sync-maint-to-master.yml \
       .github/workflows/sync-maint-to-master.yml.disabled
git commit -m "Disable maint-to-master sync temporarily"
git push origin maint master
```

Resume when ready:
```bash
git mv .github/workflows/sync-maint-to-master.yml.disabled \
       .github/workflows/sync-maint-to-master.yml
git commit -m "Re-enable maint-to-master sync"
git push origin maint master
```

## Known Limitations

1. **No support for multiple target branches**: Only syncs to `master`
2. **No cherry-pick mode**: Always merges entire branch history
3. **No selective file sync**: Syncs all changes
4. **Requires linear history**: Doesn't handle complex rebase scenarios
5. **Auto-merge requires branch protection**: Won't work on unprotected branches without configuration

These are design choices for simplicity and reliability.
