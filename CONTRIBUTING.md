# Contributing to Async Lib

Thank you for considering contributing to **Async Lib**! 🙌
We welcome contributions that improve performance, add features, fix bugs, or enhance documentation and tests.

## 🚀 How to Contribute

To contribute to this project, please follow the standard GitHub fork-and-pull workflow:

### 1. Fork the Repository

Start by [forking the repository](https://github.com/beyond-the-cloud-dev/async-lib/fork) to your own GitHub account.

### 2. Clone Your Fork

```bash
git clone https://github.com/YOUR_USERNAME/async-lib.git
cd async-lib
```

### 3. Create a New Branch

```bash
git checkout -b feature/my-awesome-feature
```

### 4. Make Your Changes

Make your changes in the appropriate files. Please follow the current coding style and conventions used in the codebase, and the [code style](dev/docs/code-style.md): class, method and variable names explain the code, and a comment is allowed only when it cannot be done otherwise.

- For Salesforce metadata: follow Salesforce best practices
- For LWC components: follow the patterns in existing components
- For Apex classes: follow the service/selector/handler patterns
- For documentation: update relevant markdown files in `website/`

If you're updating logic, add or update unit tests.

### 5. Run Tests

Before committing, ensure all tests pass:

```bash
npm test                    # Run LWC Jest tests
npm run lint                # Run ESLint
npm run prettier:verify     # Check code formatting
npm run pmd:verify          # Run PMD static analysis
npm run headers:verify      # Check the license header and version on every Apex file
```

A new Apex class or trigger starts with the same header block as the existing ones. Copy it from
any class. The version line is bumped by `scripts/release.sh`, not by hand.

CI runs Prettier, ESLint and PMD on every pull request and fails on any violation, so a
finding has to be resolved before merge. `npm run pmd` prints the same report without
failing. PMD needs Java 8+ on your PATH; `scripts/pmd.sh` downloads the pinned PMD release
into `.pmd-dist/` on first run.

The ruleset lives in `dev/pmd/ruleset.xml` and is kept identical to the shared Beyond The Cloud
ruleset. Do not weaken it to silence a finding. Either fix the code, or add a narrow
`@SuppressWarnings('PMD.RuleName')` at the class or method with a `PMD False Positives:` note
saying why. Suppressions travel with the source, which matters because consumers vendor these
classes into their own repos and scan them with their own ruleset.

### 6. Commit and Push

```bash
git add .
git commit -m "feat: add support for XYZ feature"
git push origin feature/my-awesome-feature
```

Use conventional commit messages:

- `feat:` - New feature
- `fix:` - Bug fix
- `docs:` - Documentation changes
- `test:` - Adding or updating tests
- `chore:` - Maintenance tasks

### 7. Open a Pull Request

Open a Pull Request (PR) from your fork to the main branch of the original repository:

```
https://github.com/beyond-the-cloud-dev/async-lib
```

- Base: `main`
- Compare: your feature branch

Please include:

- Clear description of the changes
- Code examples if applicable
- Screenshots for UI changes
- Reference to related issues

## ✅ Pull Request Checklist

Before submitting your PR, make sure you've:

- [ ] Written clear and concise commit messages
- [ ] Followed the [code style](dev/docs/code-style.md), in particular: code is self-explaining and comments are a last resort
- [ ] Added or updated relevant documentation (if applicable)
- [ ] Added or updated unit tests (if applicable)
- [ ] Verified that all existing tests pass (`npm test`)
- [ ] Run linting and formatting (`npm run lint`, `npm run prettier`)
- [ ] Updated the documentation site if needed, and for any public API change also `website/ai-usage.md`, the one-page contract agents read and the skills in `skills/` (take signatures from the code, not from memory)
- [ ] Added a consumer-perspective test in `dev/package-tests/consumer-app` for any new `global` surface
- [ ] Checked [API evolution rules](dev/docs/api-evolution.md) if you touched a `global` type or added an extension point
- [ ] Changed `AsyncResult__c` or `AsyncResultLink__c` by adding only: no field, object or picklist value renamed, removed or given a new meaning ([the schema is part of the API](dev/docs/api-evolution.md#the-schema-is-part-of-the-api))
- [ ] Added every new field to its page layout in `force-app/main/default/layouts` and, for `AsyncResult__c`, to `AsyncResultAccess` (a field missing from either is invisible to admins)
- [ ] Added any new `extras/` class to `extras/README.md` and to the tables in `website/introduction/packaged-install.md`
- [ ] Added any new website page to the sidebar in `website/.vitepress/config.mts` (`llms.txt` is generated from it)

## 📝 Types of Contributions

We welcome the following types of contributions:

### Code Contributions

- Async utilities and patterns
- New async features
- CI/CD improvements
- Test coverage improvements

### Documentation Contributions

- Fix typos or clarify existing docs
- Add new guides or examples
- Improve API documentation
- Add code snippets and best practices

### Bug Reports

- Use GitHub Issues to report bugs
- Include reproduction steps
- Provide error messages and logs
- Mention your Salesforce API version

### Feature Requests

- Use GitHub Issues to suggest features
- Describe the use case
- Explain why it would benefit the library

## 🛠 Development Setup

```bash
# Create scratch org for testing
sf org create scratch -f config/project-scratch-def.json -a dev
sf project deploy start -o dev

# Run tests
sf apex run test -o dev -l RunLocalTests
```

## 💬 Questions?

If you have questions about contributing:

- Check existing [Issues](https://github.com/beyond-the-cloud-dev/async-lib/issues)
- Create a new issue for questions

Thank you for helping make Async Lib better! 🚀
