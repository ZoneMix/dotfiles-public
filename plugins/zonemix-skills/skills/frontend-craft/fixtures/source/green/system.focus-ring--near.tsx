const help = 'add focus:ring-2 to the link by hand';

export const Panel = ({ mode }: { mode: string }) => (
  <main id="main" tabIndex={-1} className="outline-none">
    <h1 tabIndex={-1} style={{ outline: 'none' }}>Runs</h1>
    <Doc text="Use focus:ring-2 here" note={help} />
    <p className={mode === 'outline-none' ? 'mt-4' : 'mt-8'}>Runs</p>
    <p className="ring-0 focus:bg-card data-[state=focus]:ring-2 not-focus:ring-1">1 run</p>
    <p style={{ outline: '1px dashed var(--border-subtle)' }}>Drop a file here</p>
  </main>
);
