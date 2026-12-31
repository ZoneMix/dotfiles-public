import { Button, Icon } from '@acme/ui';

type Props = { isSaving: boolean; status: string; mutation: { isPending: boolean } };

export const Save = ({ isSaving, status, mutation }: Props) => (
  <>
    <Button><Icon name="save" /> <span>{isSaving ? 'Saving…' : 'Save bill'}</span></Button> {/* red */}
    <Button>{status === 'pending' ? 'Sending' : 'Send bill'}</Button> {/* red */}
    <Button>{status !== 'pending' ? 'Send bill' : 'Sending…'}</Button> {/* red */}
    <Button>{mutation.isPending || isSaving ? 'Please wait' : 'Close bill'}</Button> {/* red */}
  </>
);
