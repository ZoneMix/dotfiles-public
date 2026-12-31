import { useEffect, useEffectEvent, useRef, type ReactNode } from 'react';

const REFUSED =
  'behavior.no-nested-modals: a modal is already open, so this one was not opened; fix: finish the task in the first dialog, such as with an input that suggests, instead of opening a second';

const openModals: HTMLDialogElement[] = [];

export type DialogProps = {
  open: boolean;
  onClose: () => void;
  label: string;
  children: ReactNode;
};

export function Dialog({ open, onClose, label, children }: DialogProps) {
  const ref = useRef<HTMLDialogElement>(null);
  const close = useEffectEvent(onClose);

  useEffect(() => {
    const dialog = ref.current;
    if (!open || !dialog) return;
    if (openModals.length > 0) {
      console.error(REFUSED);
      close();
      return;
    }
    dialog.showModal();
    openModals.push(dialog);
    return () => {
      openModals.splice(openModals.indexOf(dialog), 1);
      if (dialog.open) dialog.close();
    };
  }, [open]);

  return (
    <dialog ref={ref} aria-label={label} onClose={() => close()}>
      {children}
    </dialog>
  );
}
