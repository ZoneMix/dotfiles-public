import { useMutation } from '@tanstack/react-query';
import { Button, Spinner } from './primitives';

type Act = { run: () => Promise<void> };

export function SaveBill({ run }: Act) {
  const mutation = useMutation({ mutationFn: run });
  return (
    <Button aria-busy={mutation.isPending} disabled={mutation.isPending} onClick={() => mutation.mutate()}>
      {mutation.isPending && <Spinner />}
      Save bill
    </Button>
  );
}

export function SendBill({ run }: Act) {
  const { isPending: sending, mutate } = useMutation({ mutationFn: run });
  return <Button aria-busy={sending} disabled={sending} onClick={() => mutate()}>Send bill</Button>;
}

export function CloseBill({ run }: Act) {
  const closing = useMutation({ mutationFn: run });
  const busy = closing.isPending;
  return <Button aria-busy={busy} onClick={() => closing.mutate()}>Close bill</Button>;
}
