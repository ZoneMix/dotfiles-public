import { LinkRow } from '../primitives';

export function HostList({ hosts }: { hosts: string[] }) {
  return (
    <ul>
      {hosts.map((h) => (
        <LinkRow key={h} as="li" href={`/hosts/${h}`} label={h} cue="→" />
      ))}
    </ul>
  );
}
