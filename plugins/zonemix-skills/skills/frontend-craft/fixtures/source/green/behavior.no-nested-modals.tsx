import { Dialog } from '../primitives';

export function ConfirmDelete({ open, onClose }: { open: boolean; onClose: () => void }) {
  return (
    <Dialog open={open} onClose={onClose} label="Delete scope">
      <p>Delete this scope?</p>
    </Dialog>
  );
}
