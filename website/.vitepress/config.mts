import { defineConfig } from 'vitepress';
import llmstxt from 'vitepress-plugin-llms';

// https://vitepress.dev/reference/site-config

const siteUrl = 'https://async.beyondthecloud.dev';
const siteTitle = 'Async Lib';
const siteDescription =
  'Open-source Apex library for managing asynchronous processes in Salesforce. Fluent API for Queueable, Batchable and Schedulable jobs, with job chaining, cloning and mocking of async jobs in unit tests. Free, MIT licensed, part of Apex Fluently by Beyond The Cloud.';

export default defineConfig({
  lang: 'en-US',
  title: siteTitle,
  description: siteDescription,
  cleanUrls: true,
  head: [
    ['link', { rel: 'icon', href: '/favicon.ico' }],
    ['meta', { name: 'author', content: 'Beyond The Cloud' }],
    ['meta', { property: 'og:type', content: 'website' }],
    ['meta', { property: 'og:site_name', content: siteTitle }],
    ['meta', { property: 'og:image', content: `${siteUrl}/og-image.png` }],
    ['meta', { name: 'twitter:card', content: 'summary_large_image' }],
    ['meta', { name: 'twitter:image', content: `${siteUrl}/og-image.png` }],
    [
      'script',
      { type: 'application/ld+json' },
      JSON.stringify({
        '@context': 'https://schema.org',
        '@type': 'SoftwareApplication',
        name: siteTitle,
        description: siteDescription,
        url: siteUrl,
        applicationCategory: 'DeveloperApplication',
        operatingSystem: 'Salesforce',
        license: 'https://opensource.org/licenses/MIT',
        codeRepository: 'https://github.com/beyond-the-cloud-dev/async-lib',
        isPartOf: {
          '@type': 'SoftwareApplication',
          name: 'Apex Fluently',
          url: 'https://apexfluently.beyondthecloud.dev'
        },
        offers: { '@type': 'Offer', price: '0', priceCurrency: 'USD' },
        author: {
          '@type': 'Organization',
          name: 'Beyond The Cloud',
          url: 'https://beyondthecloud.dev',
          sameAs: [
            'https://github.com/beyond-the-cloud-dev',
            'https://www.linkedin.com/company/beyondtheclouddev'
          ]
        }
      })
    ],
    [
      'script',
      {
        async: '',
        src: 'https://www.googletagmanager.com/gtag/js?id=G-53N22KN47H'
      }
    ],
    [
      'script',
      {},
      `window.dataLayer = window.dataLayer || [];
      function gtag(){dataLayer.push(arguments);}
      gtag('js', new Date());
      gtag('config', 'G-53N22KN47H');`
    ]
  ],
  sitemap: {
    hostname: siteUrl
  },
  vite: {
    plugins: [
      llmstxt({
        domain: siteUrl,
        details:
          'Agents: start with /ai-usage.md, the whole public API on one page with recipes and gotchas. Every other page is depth on one topic.'
      })
    ]
  },
  transformPageData(pageData) {
    const canonicalUrl = `${siteUrl}/${pageData.relativePath}`
      .replace(/index\.md$/, '')
      .replace(/\.md$/, '')
      .replace(/\/$/, '');
    pageData.frontmatter.head ??= [];
    pageData.frontmatter.head.push(
      ['link', { rel: 'canonical', href: canonicalUrl || siteUrl }],
      ['meta', { property: 'og:url', content: canonicalUrl || siteUrl }]
    );
    // Markdown twin built by vitepress-plugin-llms (llms.txt for the home page),
    // served by middleware.js on Accept: text/markdown
    const markdownPath =
      pageData.relativePath === 'index.md'
        ? 'llms.txt'
        : pageData.relativePath.replace(/\/index\.md$/, '.md');
    pageData.frontmatter.head.push([
      'link',
      {
        rel: 'alternate',
        type: 'text/markdown',
        href: `${siteUrl}/${markdownPath}`
      }
    ]);
    const pageTitle = pageData.frontmatter.title || pageData.title;
    pageData.frontmatter.head.push(
      [
        'meta',
        {
          property: 'og:title',
          content:
            pageTitle && pageTitle !== siteTitle
              ? `${pageTitle} | ${siteTitle}`
              : siteTitle
        }
      ],
      [
        'meta',
        {
          property: 'og:description',
          content:
            pageData.frontmatter.description ||
            pageData.description ||
            siteDescription
        }
      ]
    );
  },
  themeConfig: {
    logo: '/logo.png',
    search: {
      provider: 'local'
    },
    // https://vitepress.dev/reference/default-theme-config
    nav: [
      { text: 'Home', link: '/' },
      { text: 'Docs', link: '/getting-started' }
    ],

    sidebar: [
      {
        text: 'Introduction',
        collapsed: false,
        items: [
          { text: 'Getting Started', link: '/getting-started' },
          { text: 'AI Skills', link: '/ai-skills' },
          { text: 'For AI Agents', link: '/ai-usage' },
          {
            text: 'Standard Apex vs Async Lib',
            link: '/introduction/standard-apex-vs-async-lib'
          },
          { text: 'Installation', link: '/introduction/installation' },
          {
            text: 'Installing as a Package',
            link: '/introduction/packaged-install'
          },
          {
            text: 'Deploying the Source',
            link: '/introduction/source-deploy'
          }
        ]
      },
      {
        text: 'API',
        collapsed: false,
        items: [
          { text: 'Queueable', link: '/api/queueable' },
          { text: 'Chunk', link: '/api/chunk' },
          { text: 'Batchable', link: '/api/batchable' },
          { text: 'Schedulable', link: '/api/schedulable' },
          { text: 'AsyncMock', link: '/api/async-mock' },
          { text: 'AsyncCallable', link: '/api/callable' }
        ]
      },
      {
        text: 'Features',
        collapsed: false,
        items: [
          { text: 'Job Timeline', link: '/features/job-timeline' },
          { text: 'Requeue', link: '/features/requeue' },
          { text: 'Batch Failures', link: '/features/batch-failures' },
          { text: 'Logging', link: '/features/logging' },
          {
            text: 'Configuration Safety',
            link: '/features/configuration-safety'
          },
          {
            text: 'AsyncResult Cleanup',
            link: '/features/asyncresult-cleanup'
          },
          { text: 'Testing Async Jobs', link: '/features/testing-async-jobs' }
        ]
      },
      {
        text: 'Explanations',
        collapsed: false,
        items: [
          {
            text: 'Initial Queueable Chain Schedulable',
            link: '/explanations/initial-scheduled-queuable-batch-job'
          },
          {
            text: 'Job State Between Runs',
            link: '/explanations/job-state-between-runs'
          },
          {
            text: 'Chaining Across Services',
            link: '/explanations/chaining-across-services'
          },
          { text: 'Batch or Chunk?', link: '/explanations/batch-or-chunk' },
          { text: 'Job Cloning', link: '/explanations/job-cloning' },
          {
            text: 'Deep Clone in Packages',
            link: '/explanations/deep-clone-in-packages'
          },
          {
            text: 'Failures and the Chain',
            link: '/explanations/failures-and-the-chain'
          },
          {
            text: 'Expected Exceptions in Debug Logs',
            link: '/explanations/expected-exceptions-in-debug-logs'
          }
        ]
      }
    ],
    socialLinks: [
      {
        icon: 'github',
        link: 'https://github.com/beyond-the-cloud-dev/async-lib'
      },
      {
        icon: 'linkedin',
        link: 'https://www.linkedin.com/company/beyondtheclouddev'
      }
    ]
  }
});
