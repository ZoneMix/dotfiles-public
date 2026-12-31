export const Trend = ({ late }: { late: boolean }) => (
  <figure>
    <svg role="img" aria-label="Runs per day">
      <path d="M0 0H8" stroke="#3b82f6" /> {/* red */}
      <circle r="2" fill={late ? 'oklch(0.5 0.2 25)' : 'none'} /> {/* red */}
    </svg>
    <figcaption style={{ color: 'rgb(20 24 30)' }}>Runs per day</figcaption> {/* red */}
  </figure>
);
