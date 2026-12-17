import { createMarkdownRenderer } from 'vitepress';

// Both versions of every example were compiled and tested in a scratch org.
// Do the same when you change them.
const examples = [
    {
        library: 'Async Lib',
        repo: 'async-lib',
        prompt: 'Send accounts to the ERP in the background. Try 3 more times if it is down.',
        skill: 'async-lib-jobs',
        before: {
            thought: 'I catch the error, count the attempts and enqueue the job again with a longer delay.',
            code: `public void execute(QueueableContext context) {
    try {
        ErpClient.send(accountIds);
    } catch (CalloutException error) {
        if (attempt > 3) {
            throw error;
        }

        System.enqueueJob(
            new AccountSyncJob(accountIds, attempt + 1),
            attempt
        );
    }
}`
        },
        after: {
            thought: 'Async Lib has retries built in. I set how many and how long to wait between them.',
            code: `public override void work() {
    ErpClient.send(accountIds);
}

Async.queueable(new AccountSyncJob(accountIds))
    .retry(3)
    .backoff(Backoff.exponential(1))
    .restoreStateOnRetry()
    .enqueue();`
        }
    }
];

export default {
    async load() {
        const md = await createMarkdownRenderer(process.cwd());
        const render = ({ thought, code }) => ({
            thought,
            lines: code.split('\n').length,
            html: md.render('```apex:no-line-numbers\n' + code + '\n```')
        });

        return {
            title: 'Your AI agent can write Async Lib code',
            intro: 'Add the free skills, and Claude Code, Cursor, Codex or GitHub Copilot knows the library.',
            installLink: '/ai-skills#install',
            examples: examples.map(example => ({
                ...example,
                before: render(example.before),
                after: render(example.after)
            }))
        };
    }
};
