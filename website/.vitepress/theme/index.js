import { h } from 'vue';
import DefaultTheme from 'vitepress/theme';
import AiSkillExample from './components/AiSkillExample.vue';
import BTCFooter from './components/BTCFooter.vue';
import JobTimelineDemo from './components/JobTimelineDemo.vue';
import './custom.css';

export default {
    extends: DefaultTheme,
    Layout() {
        return h(DefaultTheme.Layout, null, {
            'home-hero-image': () => h(JobTimelineDemo),
            'home-features-before': () => h(AiSkillExample),
            'layout-bottom': () => h(BTCFooter, { context: 'async-lib' })
        });
    },
    enhanceApp({ app }) {
        app.component('BTCFooter', BTCFooter);
    }
};
