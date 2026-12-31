import { useReducer } from 'react';

export function Sections() {
  const [open, toggle] = useReducer((v: boolean) => !v, false); // red
  return (
    <div role="tablist">
      <span role="tab" aria-selected={open} onClick={toggle}>Hosts</span>
    </div>
  );
}
