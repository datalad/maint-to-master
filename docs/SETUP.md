# Testing with Personal Access Token (PAT)

## Why a PAT is Needed

The workflow has two modes:

1. **Fast-Forward Mode** (works with `GITHUB_TOKEN`):
   - Directly pushes maint to master when no divergence exists
   - No PR creation, so default token is sufficient

2. **PR Mode** (requires `GH_PAT`):
   - Creates/updates PRs when master has diverged
   - GitHub blocks PR creation from `GITHUB_TOKEN` in push-triggered workflows
   - Requires a Personal Access Token with PR permissions

## Setup Instructions for yarikoptic-test

### Step 1: Create a Personal Access Token

#### Option A: Fine-Grained PAT (Recommended - More Secure)

1. Go to https://github.com/settings/tokens?type=beta
2. Click "Generate new token"
3. Configure:
   - **Token name**: `yarikoptic-test-maint-sync`
   - **Expiration**: 90 days (or custom)
   - **Repository access**: Select "Only select repositories"
     - Choose: `yarikoptic-test-dandisets/*` (or specific test repos)
   - **Permissions**:
     - Repository permissions:
       - Contents: Read and write
       - Pull requests: Read and write
       - Workflows: Read and write (if updating workflows)
4. Click "Generate token"
5. **COPY THE TOKEN** - you won't see it again!

#### Option B: Classic PAT (Simpler but Broader Permissions)

1. Go to https://github.com/settings/tokens
2. Click "Generate new token (classic)"
3. Configure:
   - **Note**: `yarikoptic-test-maint-sync`
   - **Expiration**: 90 days
   - **Scopes**: Check `repo` (Full control of private repositories)
4. Click "Generate token"
5. **COPY THE TOKEN**

### Step 2: Add PAT to Test Repository

#### Using GitHub Web Interface

1. Go to test repository: https://github.com/yarikoptic-test-dandisets/test-maint-to-master-sync-XXXXXXXX
2. Click Settings → Secrets and variables → Actions
3. Click "New repository secret"
4. Enter:
   - **Name**: `GH_PAT`
   - **Secret**: Paste your token
5. Click "Add secret"

#### Using gh CLI

```bash
# Set the PAT for a specific repository
gh secret set GH_PAT --repo yarikoptic-test-dandisets/test-maint-to-master-sync-XXXXXXXX

# When prompted, paste your PAT and press Enter
# Or pipe it directly:
echo "ghp_your_token_here" | gh secret set GH_PAT --repo yarikoptic-test-dandisets/test-maint-to-master-sync-XXXXXXXX
```

### Step 3: Update Workflow to Use PAT

The workflow files need to reference `GH_PAT` instead of `GITHUB_TOKEN`:

#### Update sync-maint-to-master.yml

```bash
cd test-workflows

# Update checkout step
sed -i 's/token: \${{ secrets.GITHUB_TOKEN }}/token: ${{ secrets.GH_PAT }}/' sync-maint-to-master.yml

# Update all GH_TOKEN references
sed -i 's/GH_TOKEN: \${{ secrets.GITHUB_TOKEN }}/GH_TOKEN: ${{ secrets.GH_PAT }}/' sync-maint-to-master.yml
```

Or manually edit these lines:

**Line ~23** (checkout step):
```yaml
- name: Check out repository
  uses: actions/checkout@v4
  with:
    fetch-depth: 0
    token: ${{ secrets.GH_PAT }}  # Changed from GITHUB_TOKEN
```

**Lines with `GH_TOKEN` env** (multiple steps):
```yaml
env:
  GH_TOKEN: ${{ secrets.GH_PAT }}  # Changed from GITHUB_TOKEN
```

### Step 4: Run Updated Test

```bash
cd /home/yoh/proj/datalad/datalad-maint-enh-maint-to-master

# Run test with updated workflow
./test-maint-to-master-workflow.sh
```

## What to Expect

### Test 1: No Divergence (Fast-Forward)
- ✅ Should work with or without PAT
- Workflow exits early (no sync needed)

### Test 2: Divergence Without Conflicts (First PR)
- ⚠️ Requires PAT to create PR
- **With PAT**: PR created, auto-merge enabled
- **Without PAT**: Error "GitHub Actions is not permitted to create or approve pull requests"

### Test 3: PR Updates
- ⚠️ Requires PAT
- **With PAT**: PR updated, comment added
- **Without PAT**: Error on PR comment

### Test 4: Merge Conflicts
- ⚠️ Requires PAT
- **With PAT**: PR created with conflict notice
- **Without PAT**: Error on PR creation

## Testing Fast-Forward Mode Separately

You can test just the fast-forward functionality without a PAT:

```bash
# Create a test scenario with no divergence
cd test-repository
git checkout maint
echo "bugfix" >> README.md
git add README.md
git commit -m "Add bugfix to maint"
git push origin maint

# Workflow should fast-forward master to maint (no PR)
# Check the workflow run:
gh run list --workflow=sync-maint-to-master.yml --limit 1
```

Expected output in workflow:
```
⚡ Master can be fast-forwarded to maint (no divergence)
Fast-forwarding master to maint...
✅ Successfully fast-forwarded master to abc1234
📝 Commits added to master:
abc1234 Add bugfix to maint
```

## Verifying PAT is Working

After adding the PAT, verify it's accessible:

```bash
# Check secrets are set (won't show values)
gh secret list --repo yarikoptic-test-dandisets/test-maint-to-master-sync-XXXXXXXX

# Should show:
# GH_PAT  Updated YYYY-MM-DD
```

Then trigger a workflow that needs PR creation:

```bash
cd test-repository

# Create divergence
git checkout master
echo "feature" >> README.md
git add README.md
git commit -m "Add feature to master"
git push origin master

git checkout maint
echo "fix" >> README.md
git add README.md
git commit -m "Add fix to maint"
git push origin maint

# Check workflow succeeded
gh run view --log | grep -i "pr created"
```

## Troubleshooting

### Error: "Resource not accessible by integration"
- **Cause**: Using `GITHUB_TOKEN` instead of `GH_PAT`
- **Solution**: Update workflow to use `GH_PAT` (see Step 3)

### Error: "Bad credentials"
- **Cause**: PAT is invalid, expired, or not set correctly
- **Solution**:
  1. Check token hasn't expired
  2. Verify secret is named exactly `GH_PAT`
  3. Re-generate and re-add the PAT

### Error: "Not Found" when accessing secret
- **Cause**: Secret not added to repository
- **Solution**: Complete Step 2 to add secret

### Workflow shows "GH_PAT: ***" but still fails
- **Cause**: Workflow file still references `GITHUB_TOKEN`
- **Solution**: Check all lines were updated in Step 3

## Security Notes

1. **Token Scope**: Fine-grained PATs are more secure as they limit repository access
2. **Expiration**: Set reasonable expiration (90 days recommended)
3. **Rotation**: When token expires, generate new one and update secret
4. **Audit**: Review token usage periodically in GitHub settings

## For Production (datalad/datalad)

When deploying to the main DataLad repository:

1. Create a bot account (optional but recommended): `datalad-sync-bot`
2. Grant bot write access to datalad/datalad
3. Generate PAT from bot account
4. Add PAT as organization secret (accessible to datalad/datalad)
5. Use `${{ secrets.DATALAD_SYNC_PAT }}` in workflow

This keeps the automation separate from personal accounts.
