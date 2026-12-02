import { useState } from 'react';

const TOTAL_REQUESTS = 50;

export default function SimulateUsersPanel() {
  const [tally, setTally] = useState(null);
  const [running, setRunning] = useState(false);

  async function simulate() {
    setRunning(true);
    setTally(null);

    const promises = Array.from({ length: TOTAL_REQUESTS }, () =>
      fetch('/api/health', { credentials: 'include' })
        .then((r) => (r.ok ? r.json() : null))
        .catch(() => null)
    );

    const results = await Promise.allSettled(promises);
    const counts = {};
    for (const r of results) {
      const hostname = r.status === 'fulfilled' && r.value?.hostname;
      if (hostname) {
        counts[hostname] = (counts[hostname] || 0) + 1;
      } else {
        counts['(error)'] = (counts['(error)'] || 0) + 1;
      }
    }
    setTally(counts);
    setRunning(false);
  }

  return (
    <div className="simulate-panel">
      <button className="btn btn-simulate" onClick={simulate} disabled={running}>
        {running ? 'Running...' : '\u26A1 Simulate Users'}
      </button>

      {tally && (
        <div className="simulate-results">
          {Object.entries(tally).map(([host, count]) => (
            <span key={host} className="simulate-host">
              {host}: <strong>{count} hits</strong>
            </span>
          ))}
        </div>
      )}
    </div>
  );
}
