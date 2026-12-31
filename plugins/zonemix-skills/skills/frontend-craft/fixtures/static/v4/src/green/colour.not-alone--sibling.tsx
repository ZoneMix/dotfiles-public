export const Option = ({ on, label }: { on: boolean; label: string }) => (
  <label>
    <input type="checkbox" checked={on} readOnly />
    <span className={on ? 'text-kind-agent' : 'opacity-60'}>{label}</span>
  </label>
);
