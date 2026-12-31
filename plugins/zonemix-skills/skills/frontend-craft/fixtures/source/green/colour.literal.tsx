export const Trend = ({ late, kind }: { late: boolean; kind: string }) => (
  <figure>
    <svg role="img" aria-label="Runs per day">
      <path d="M0 0H8" stroke="var(--chart-line)" />
      <circle r="2" fill={late ? 'var(--chart-late)' : 'none'} />
      <rect fill="url(#abc123)" />
    </svg>
    <figcaption style={{ '--kind': '#3b82f6', color: `var(--kind-${kind})` }}>Runs per day, build #3b82f6</figcaption>
  </figure>
);
