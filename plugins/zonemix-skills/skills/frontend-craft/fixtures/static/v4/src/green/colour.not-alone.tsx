export const Segment = ({ chosen, n }: { chosen: number; n: number }) => (
  <button className={chosen === n ? 'text-kind-agent underline' : 'text-kind-agent/60'}>{n}</button>
);
