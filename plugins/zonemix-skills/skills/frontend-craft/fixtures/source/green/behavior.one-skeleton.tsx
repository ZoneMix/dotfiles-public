import { useQuery } from '@tanstack/react-query';
import { AsyncView } from '../primitives';

export function Scopes() {
  const query = useQuery({ queryKey: ['scopes'], queryFn: (): Promise<string[]> => fetch('/api/scopes').then((r) => r.json()) });
  return (
    <AsyncView
      result={query}
      skeleton={<p>Scope name</p>}
      empty={<p>No scopes yet</p>}
      error={(e) => <p>{String(e)}</p>}
      isEmpty={(rows) => rows.length === 0}
    >
      {(rows) => <p>{rows.join(', ')}</p>}
    </AsyncView>
  );
}
