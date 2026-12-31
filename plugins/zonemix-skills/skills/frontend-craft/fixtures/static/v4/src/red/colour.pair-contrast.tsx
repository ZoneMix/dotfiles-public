export const Segment = ({ chosen, n, pick }: { chosen: number; n: number; pick: (n: number) => void }) => (
  <button
    className={chosen === n
      ? 'bg-pair-card text-pair-ink underline'
      : 'bg-pair-raised text-pair-subtle hover:bg-pair-hover'}
    aria-pressed={chosen === n}
    onClick={() => pick(n)}
  >
    {n}
  </button>
);
