export function SaveScope({ onSave }: { onSave: () => void }) {
  return (
    <form>
      <button /* red */ type="button" onClick={onSave}>Save scope</button>
    </form>
  );
}
