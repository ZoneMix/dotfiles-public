import { useState } from 'react';

export function ReportTabs() {
  const [tab, setTab] = useState('summary'); // red
  return <p onClick={() => setTab('hosts')}>{tab}</p>;
}
