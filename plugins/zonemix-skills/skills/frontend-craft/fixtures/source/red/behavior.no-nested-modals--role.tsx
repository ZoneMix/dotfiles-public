export function Drawer({ children }: { children: React.ReactNode }) {
  return (
    <div /* red */ role="dialog" aria-modal="true">
      {children}
    </div>
  );
}
