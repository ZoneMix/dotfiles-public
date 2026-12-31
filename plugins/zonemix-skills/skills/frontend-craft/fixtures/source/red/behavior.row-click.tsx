export function HostList({ hosts }: { hosts: string[] }) {
  return (
    <ul>
      {hosts.map((h) => (
        <li key={h}>
          <a /* red */ href={`/hosts/${h}`}>{h}</a>
        </li>
      ))}
    </ul>
  );
}
