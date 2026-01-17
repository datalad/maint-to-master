# Quick Start: Maint-to-Master Sync

## TL;DR

Automated workflow that syncs `maint` branch fixes to `master`:
- **90% of cases**: Fast-forward (instant, no PR)
- **10% of cases**: PR when master has diverged

## How It Works

```
maint has fix → Workflow checks → master not diverged? → Fast-forward master ✅
                                 ↓
                                 master diverged? → Create/update PR 📋
```

## Two Modes

### Mode 1: Fast-Forward (No PR Needed)
**When**: Master hasn't diverged (is ancestor of maint)

```bash
# Example timeline:
Time 0:00 - Developer pushes fix to maint
Time 0:15 - Workflow detects: master can be fast-forwarded
Time 0:20 - Master updated to match maint
# Done! No PR, no waiting for CI
```

**Perfect for**: Post-release period when only bug fixes happen

### Mode 2: PR-Based (When Diverged)
**When**: Master has commits not in maint (features/enhancements)

```bash
# Example timeline:
Time 0:00 - Developer pushes fix to maint
Time 0:15 - Workflow detects: master has diverged
Time 0:30 - PR created: "Sync maint → master (3 commits)"
Time 0:35 - CI starts running on PR
Time 5:00 - CI passes
Time 5:01 - PR auto-merges
# Done! Fix is in master
```

**Perfect for**: Active development when master has new features

## Testing (Without PAT - Fast-Forward Only)

The fast-forward mode works with default `GITHUB_TOKEN`:

```bash
cd /home/yoh/proj/datalad/datalad-maint-enh-maint-to-master
./test-maint-to-master-workflow.sh
```

**Expected Results**:
- ✅ Test 1: No divergence (silent) - PASS
- ✅ Test 1b: Fast-forward - PASS (master updated, no PR)
- ⚠️ Test 2-4: PR modes - FAIL (need PAT for PR creation)

## Testing (With PAT - Full Functionality)

For complete testing including PR mode, follow [TESTING-WITH-PAT.md](TESTING-WITH-PAT.md):

1. Create PAT with `repo` scope
2. Add as secret: `GH_PAT`
3. Update workflow to use PAT
4. Run tests

**Expected Results**: All tests pass ✅

## Production Deployment

### Step 1: Add PAT to Repository
```bash
# Create PAT at: https://github.com/settings/tokens
# Add to repository secrets as GH_PAT
```

### Step 2: Deploy Workflows
```bash
cd /path/to/datalad
cp test-workflows/*.yml .github/workflows/

# Update to use GH_PAT instead of GITHUB_TOKEN
sed -i 's/GITHUB_TOKEN/GH_PAT/g' .github/workflows/sync-maint-to-master.yml
```

### Step 3: Push to Both Branches
```bash
git add .github/workflows/
git commit -m "Add automated maint-to-master sync"
git push origin master

git checkout maint
git merge master
git push origin maint
```

### Step 4: Test
```bash
# Make a test commit to maint
git checkout maint
echo "test" >> README.md
git add README.md
git commit -m "Test sync workflow"
git push origin maint

# Watch it work:
gh run watch
```

## Daily Operation

### Most Common: Fast-Forward (No Action Required)
1. Developer pushes fix to `maint`
2. Workflow automatically updates `master`
3. No PR, no notification, just works

### When Master Diverges: PR Workflow
1. Developer pushes fix to `maint`
2. Workflow creates PR
3. CI runs
4. PR auto-merges when CI passes
5. (Or) Manual merge if conflicts

### If Conflicts Occur
1. Workflow creates PR with conflict notice
2. Developer checks out `maint-to-master` branch:
   ```bash
   git fetch origin
   git checkout maint-to-master
   # Resolve conflicts
   git add .
   git commit
   git push origin maint-to-master
   ```
3. CI re-runs, PR auto-merges

## Monitoring

```bash
# Recent workflow runs
gh run list --workflow=sync-maint-to-master.yml --limit 5

# Open sync PRs
gh pr list --head maint-to-master

# View specific run
gh run view <run-id> --log
```

## Files Reference

- `test-workflows/sync-maint-to-master.yml` - Main workflow
- `test-workflows/cleanup-sync-branch.yml` - Branch cleanup
- `test-maint-to-master-workflow.sh` - Test script
- `MAINT-TO-MASTER-SYNC-SOLUTION.md` - Full documentation
- `TESTING-WITH-PAT.md` - PAT setup guide
- `QUICK-START.md` - This file

## Support

Questions? Check the full documentation:
- [MAINT-TO-MASTER-SYNC-SOLUTION.md](MAINT-TO-MASTER-SYNC-SOLUTION.md) - Complete guide
- [TESTING-WITH-PAT.md](TESTING-WITH-PAT.md) - Testing instructions

---

**Status**: ✅ Ready for production (requires PAT for full functionality)
**Fast-Forward Mode**: ✅ Works with default GITHUB_TOKEN
**PR Mode**: ⚠️ Requires GH_PAT secret
