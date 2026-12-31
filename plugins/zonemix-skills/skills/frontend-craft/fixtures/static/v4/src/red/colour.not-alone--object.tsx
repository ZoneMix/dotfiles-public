const cn = (...parts: (string | Record<string, boolean>)[]) => parts.map(String).join(' ');

export const Item = ({ done, label }: { done: boolean; label: string }) => (
  <li className={cn('px-2', { 'text-kind-agent': done, 'opacity-50': !done })}>{label}</li>
);
