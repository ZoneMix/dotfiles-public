const LEVELS = {
  critical: { symbol: '◆', word: 'Critical' },
  high: { symbol: '▲', word: 'High' },
  medium: { symbol: '■', word: 'Medium' },
  low: { symbol: '▼', word: 'Low' },
  info: { symbol: '○', word: 'Info' },
} as const;

export type SeverityLevel = keyof typeof LEVELS;

export function Severity({ level }: { level: SeverityLevel }) {
  const { symbol, word } = LEVELS[level];
  return (
    <span data-severity={level}>
      <span aria-hidden="true">{symbol}</span> {word}
    </span>
  );
}
