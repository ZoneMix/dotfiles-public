export const Status = ({ status }: { status: string }) => (
  <span className={status === 'up' ? 'text-kind-agent' : 'opacity-60'}>{status}</span>
);
