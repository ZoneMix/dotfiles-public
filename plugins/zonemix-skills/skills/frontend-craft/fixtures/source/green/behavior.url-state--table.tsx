import { useState } from 'react';

export function Table({ rows }: { rows: string[] }) {
  const [expanded, setExpanded] = useState(false);
  return <p onClick={() => setExpanded(!expanded)}>{expanded ? rows.join(', ') : rows[0]}</p>;
}
