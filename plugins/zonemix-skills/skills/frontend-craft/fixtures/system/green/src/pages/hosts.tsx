export const Hosts = ({ at }: { at: Date }) => (
  <main>
    <p className="flex gap-2 bg-card p-4 text-ink">{at.toLocaleDateString()}</p>
    <p className="flex gap-2 p-4">Nothing yet</p>
  </main>
);
