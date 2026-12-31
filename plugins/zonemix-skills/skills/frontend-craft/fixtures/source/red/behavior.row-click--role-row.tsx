export function AgentRow({ name }: { name: string }) {
  return (
    <div role="row">
      <span role="cell">
        <a /* red */ href={`/agents/${name}`}>{name}</a>
      </span>
    </div>
  );
}
