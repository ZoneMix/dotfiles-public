import { Severity } from '../primitives';

export function Level() {
  return (
    <span className="status-list text-kind-agent">
      <Severity level="high" />
    </span>
  );
}
