export default {
  content: ['./src/**/*.{html,svelte,tsx,css}'],
  theme: {
    extend: {
      colors: {
        'kind-agent': 'rgb(var(--kind-agent) / <alpha-value>)',
        brand: '#2b5fd9',
        'pair-card': 'rgb(var(--pair-card) / <alpha-value>)',
        'pair-raised': 'rgb(var(--pair-raised) / <alpha-value>)',
        'pair-hover': 'rgb(var(--pair-hover) / <alpha-value>)',
        'pair-ink': 'rgb(var(--pair-ink) / <alpha-value>)',
        'pair-subtle': 'rgb(var(--pair-subtle) / <alpha-value>)',
        'pair-danger': 'var(--pair-danger)',
      },
    },
  },
};
