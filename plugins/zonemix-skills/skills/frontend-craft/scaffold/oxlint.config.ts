import { withBaseline } from 'outtrue';
import recommended from 'outtrue/configs/recommended.json' with { type: 'json' };
import { defineConfig } from 'oxlint';
import baseline from './lint/outtrue-baseline.json' with { type: 'json' };
import { insideDesignSystem, primitives, uiRules } from './lint/ui-rules.mjs';

export default defineConfig(withBaseline({
  extends: [recommended],
  settings: { outtrue: { primitives } },
  rules: uiRules,
  overrides: [{ files: ['src/design-system/**'], rules: insideDesignSystem }],
}, baseline));
