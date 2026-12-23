import { h } from 'vue';
import DefaultTheme from 'vitepress/theme';
import AiSkillExample from './components/AiSkillExample.vue';
import AiSkillsEyebrow from './components/AiSkillsEyebrow.vue';
import BTCFooter from './components/BTCFooter.vue';
import JobTimelineDemo from './components/JobTimelineDemo.vue';
import './custom.css';

export default {
    extends: DefaultTheme,
    Layout() {
        return h(DefaultTheme.Layout, null, {
            'home-hero-image': () => h(JobTimelineDemo),
            'home-hero-info-before': () => h(AiSkillsEyebrow),
            'layout-bottom': () => h(BTCFooter, { context: 'async-lib' })
        });
    },
    enhanceApp({ app }) {
        app.component('AiSkillExample', AiSkillExample);
        app.component('BTCFooter', BTCFooter);
    }
};
