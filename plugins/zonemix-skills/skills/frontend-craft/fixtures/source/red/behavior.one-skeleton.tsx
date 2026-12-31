import { useQuery } from '@tanstack/react-query';

export function Hosts() {
  const query = useQuery({ queryKey: ['hosts'], queryFn: () => fetch('/api/hosts').then((r) => r.json()) });
  if (query.isLoading) return <p>Loading hosts</p>; // red
  return <p>{String(query.data)}</p>;
}
