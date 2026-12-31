export const Segment = ({ chosen, n }: { chosen: number; n: number }) => (
  <button className={chosen === n ? 'bg-kind-agent/20 text-kind-agent' : 'text-kind-agent/60'}>{n}</button>
);
