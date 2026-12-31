import { useQuery } from '@tanstack/react-query';

export function Scopes() {
  const query = useQuery({ queryKey: ['scopes'], queryFn: (): Promise<string[]> => fetch('/api/scopes').then((r) => r.json()) });
  if (query.data?.length === 0) return <p>No scopes yet</p>; // red
  return <p>{query.data?.join(', ')}</p>;
}
