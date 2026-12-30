<div align="center">
  <a href="https://async.beyondthecloud.dev">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="./website/public/logo.png">
      <img alt="Async Lib logo" src="./website/public/logo.png" height="98">
    </picture>
  </a>
  <h1><a href="https://async.beyondthecloud.dev">Async Lib</a></h1>

<a href="https://beyondthecloud.dev"><img alt="Beyond The Cloud logo" src="https://img.shields.io/badge/MADE_BY_BEYOND_THE_CLOUD-555?style=for-the-badge"></a>

<img alt="API version" src="https://img.shields.io/badge/api-v65.0-blue?style=for-the-badge">
<a href="https://github.com/beyond-the-cloud-dev/soql-lib/blob/main/LICENSE"><img alt="License" src="https://img.shields.io/badge/license-mit-green?style=for-the-badge"></a>
<img alt="GitHub Repo stars" src="https://img.shields.io/github/stars/beyond-the-cloud-dev/async-lib?style=for-the-badge&logo=github&color=blue">
<img alt="GitHub Release" src="https://img.shields.io/github/v/release/beyond-the-cloud-dev/async-lib?display_name=tag&style=for-the-badge&color=blue">
<img alt="Codecov" src="https://img.shields.io/codecov/c/github/beyond-the-cloud-dev/async-lib?style=for-the-badge">
</div>

---

The Async Lib provides easy way for managing asynchronous processes in Salesforce.

Async Lib is part of [Apex Fluently](https://apexfluently.beyondthecloud.dev/), a suite of production-ready Salesforce libraries by Beyond the Cloud.

For more details and examples, please look into this [post](https://blog.beyondthecloud.dev/blog/apex-queueable-processing-framework).

## Documentation

Visit https://async.beyondthecloud.dev/ to view the full documentation.

## Features

- **Queueable Chain**: Eliminate the issues with "Too many queueable jobs" by using the `Async.queueable()` method to enqueue jobs in both synchronous and asynchronous context.
  - Framework will automatically handle the chaining of jobs, allowing you to enqueue multiple jobs without hitting the limit, in the same time using as many jobs as possible.
  - Each job will get its own Custom Job ID, which can be used to track the job status.
  - Async Result Custom Object will be created for each job, allowing you to track the status of each job.
  - Support for finalizers, which are executed after the job is processed, allowing you to handle any finalization logic.
  - Allows for manually adding jobs to chain
- **Schedulable Jobs**: Schedule jobs to run at specific times using the `Async.schedulable()` method.
  - Convert any `QueueableJob` or `Database.Batchable` into a schedulable job, by using the `asSchedulable()` method.
  - Support easier cron expressions using the `CronBuilder` class.
- **Batchable Jobs**: Execute batch jobs using the `Async.batchable()` method.
  - Failed batch scopes are recorded on `AsyncResult__c` and reported to your logger, governor limit errors included, when the batch implements `Database.RaisesPlatformEvents`.
  - Run the failed records again with `Async.requeueBatchFailures()`.
- **Custom Metadata Configuration**: Configure the QueueableJob settings using the `QueueableJobSettings__mdt` custom metadata type to enable or disable jobs, and to control the creation of Async Result records.
- **Custom Object for Async Results**: The `AsyncResult__c` custom object is created for each processed queueable job, allowing you to track the chained job status and details.

## Installation

Two ways in. Pick one.

### Unlocked package

<a href="https://async.beyondthecloud.dev/introduction/installation">
  <img alt="Install Unlocked Package" src="https://img.shields.io/badge/Install-Unlocked%20Package-blue?style=for-the-badge&logo=salesforce">
</a>

Versioned, uninstallable, upgrades by installing the next version. Every class carries the `btcdev.` prefix and a few features need one class deployed from [`extras/`](./extras). Guide: [Installing as a Package](https://async.beyondthecloud.dev/introduction/packaged-install).

### Source deploy

<a href="https://githubsfdeploy.herokuapp.com?owner=beyond-the-cloud-dev&repo=async-lib&ref=v3.2.0">
  <img alt="Deploy to Salesforce"
       src="https://raw.githubusercontent.com/afawcett/githubsfdeploy/master/deploy.png">
</a>

Or with the CLI:

```bash
git clone https://github.com/beyond-the-cloud-dev/async-lib.git
cd async-lib
sf project deploy start --source-dir force-app --target-org your-org
```

No namespace, nothing extra to set up, upgrades by redeploying the next tag. Guide: [Deploying the Source](https://async.beyondthecloud.dev/introduction/source-deploy).

## AI Skills

Skills that teach AI coding agents (Claude Code, Cursor, Codex, GitHub Copilot) how to write jobs, chains, retries and chunk jobs, and how to test them:

```bash
npx skills add beyond-the-cloud-dev/async-lib
```

The files are in [`skills`](./skills). Read more in the [documentation](https://async.beyondthecloud.dev/ai-skills).

## What's in this repo

| Folder | For | What it is |
| --- | --- | --- |
| `force-app` | everyone | the library |
| `extras` | packaged installs | the one class you deploy into your org |
| `website` | everyone | the docs site |
| `release-notes` | everyone | what changed in each version |
| `scripts`, `config` | maintainers | release, PMD and header scripts, scratch org definition |
| `dev` | maintainers | tests, demos and rules for working on the library. You don't need it to use Async Lib |

## Contributors

<a href="https://github.com/beyond-the-cloud-dev/async-lib/graphs/contributors">
  <img src="https://contrib.rocks/image?repo=beyond-the-cloud-dev/async-lib" />
</a>

# License notes:
- For proper license management each repository should contain LICENSE file similar to this one.
- each original class should contain copyright mark: © Copyright 2025, Beyond The Cloud Dev Authors
