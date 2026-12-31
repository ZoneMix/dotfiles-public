import parser from '@typescript-eslint/parser';
import outtrue from 'outtrue';
import { insideDesignSystem, primitives, uiRules } from './lint/ui-rules.mjs';

export default [
  {
    files: ['src/**/*.{js,jsx,ts,tsx}'],
    languageOptions: { parser, parserOptions: { ecmaFeatures: { jsx: true } } },
    plugins: { outtrue },
    settings: { outtrue: { primitives } },
    rules: { ...outtrue.configs.recommended.rules, ...uiRules },
  },
  { files: ['src/design-system/**'], rules: insideDesignSystem },
];
