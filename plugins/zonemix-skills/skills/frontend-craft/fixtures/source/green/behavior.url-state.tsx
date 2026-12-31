import { useUrlState } from '../primitives';

export function ReportTabs() {
  const [tab, setTab] = useUrlState('tab', ['summary', 'hosts']);
  return (
    <div role="tablist">
      <span role="tab" aria-selected={tab === 'summary'} onClick={() => setTab('summary')}>Summary</span>
      <span role="tab" aria-selected={tab === 'hosts'} onClick={() => setTab('hosts')}>Hosts</span>
    </div>
  );
}
