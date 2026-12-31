export const Row = ({ picked, name }: { picked: boolean; name: string }) => (
  <div className={`px-2 ${picked ? 'bg-kind-agent/10' : ''}`}>{name}</div>
);
