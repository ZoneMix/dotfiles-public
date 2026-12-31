export const Tab = ({ current, id, label }: { current: string; id: string; label: string }) => (
  <button role="tab" aria-selected={current === id} className={current === id ? 'bg-kind-agent/20 text-kind-agent' : ''}>
    {label}
  </button>
);
