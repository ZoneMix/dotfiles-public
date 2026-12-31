import { useQuery } from '@tanstack/react-query';
import { Button } from '../green/primitives';

export function Hosts() {
  const { data, isFetching, refetch } = useQuery({ queryKey: ['hosts'], queryFn: () => fetch('/api/hosts').then((r) => r.json()) }); // red
  return (
    <section>
      <Button aria-busy={isFetching} onClick={() => refetch()}>Refresh hosts</Button>
      <p>{isFetching ? 'Loading hosts' : String(data)}</p>
    </section>
  );
}
