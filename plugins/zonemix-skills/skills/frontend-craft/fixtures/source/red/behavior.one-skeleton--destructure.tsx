import { useQuery } from '@tanstack/react-query';

export function Agents() {
  const { data, isPending } = useQuery({ queryKey: ['agents'], queryFn: () => fetch('/api/agents').then((r) => r.json()) }); // red
  return <p>{isPending ? 'Loading agents' : String(data)}</p>;
}
