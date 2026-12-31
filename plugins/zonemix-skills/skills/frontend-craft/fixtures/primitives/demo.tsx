import { StrictMode, useEffect, useState } from 'react';
import { createRoot } from 'react-dom/client';
import { AsyncView, Box, Dialog, LinkRow, Severity, useUrlState, type AsyncResult } from '../../primitives';
import './styles.css';

type Item = { id: string; name: string };

const TABS = ['overview', 'findings', 'hosts'] as const;
const TAB_LABELS: Record<(typeof TABS)[number], string> = { overview: 'Overview', findings: 'Findings', hosts: 'Hosts' };
const ROWS = [
  { href: '#payments-api', label: 'Payments API' },
  { href: '#billing-portal', label: 'Billing portal' },
  { href: '#status-page', label: 'Status page' },
];

function useItems(): AsyncResult<Item[]> {
  const [result, setResult] = useState<AsyncResult<Item[]>>({ status: 'pending' });
  useEffect(() => {
    let live = true;
    fetch('./api/items')
      .then((r) => {
        if (!r.ok) throw new Error(`items returned ${r.status}`);
        return r.json() as Promise<Item[]>;
      })
      .then(
        (data) => { if (live) setResult({ status: 'success', data }); },
        (error: unknown) => { if (live) setResult({ status: 'error', error }); },
      );
    return () => { live = false; };
  }, []);
  return result;
}

function Sections() {
  const [tab, setTab] = useUrlState('tab', TABS);
  return (
    <section>
      <div role="tablist" aria-label="Sections">
        {TABS.map((t) => (
          <button key={t} type="button" role="tab" aria-selected={t === tab} onClick={() => setTab(t)}>
            {TAB_LABELS[t]}
          </button>
        ))}
      </div>
      <div role="tabpanel">{TAB_LABELS[tab]} panel</div>
    </section>
  );
}

function Items() {
  const items = useItems();
  return (
    <AsyncView
      result={items}
      skeleton={<ul aria-hidden="true"><li>Item name</li><li>Item name</li><li>Item name</li></ul>}
      empty={<p>No items yet</p>}
      error={(e) => <p>Could not load items: {String(e)}</p>}
    >
      {(data) => <ul>{data.map((i) => <li key={i.id}>{i.name}</li>)}</ul>}
    </AsyncView>
  );
}

function Settings() {
  const [settings, setSettings] = useState(false);
  const [details, setDetails] = useState(false);
  return (
    <section>
      <button type="button" onClick={() => setSettings(true)}>Open settings</button>
      <Dialog open={settings} onClose={() => setSettings(false)} label="Settings">
        <p>Settings</p>
        <button type="button" onClick={() => setDetails(true)}>Open details</button>
        <button type="button" onClick={() => setSettings(false)}>Close settings</button>
      </Dialog>
      <Dialog open={details} onClose={() => setDetails(false)} label="Details">
        <p>Details</p>
      </Dialog>
    </section>
  );
}

function Demo() {
  return (
    <main>
      <h1>Primitives demo</h1>
      <Sections />
      <ul aria-label="Scopes">
        {ROWS.map((r) => <LinkRow key={r.href} as="li" href={r.href} label={r.label} cue="→" />)}
      </ul>
      <Items />
      <Box data-demo="box" gap="8" padding="16" surface="card" radius="card" border>
        <p>
          <Severity level="critical" /> <Severity level="high" /> <Severity level="low" />
        </p>
      </Box>
      <Settings />
    </main>
  );
}

createRoot(document.getElementById('root')!).render(<StrictMode><Demo /></StrictMode>);
