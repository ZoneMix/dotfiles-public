import { Button, Spinner } from '@acme/ui';

export const Save = ({ isSaving, form }: { isSaving: boolean; form: { pending: boolean } }) => (
  <>
    <Button>{isSaving ? 'Saving' : 'Save bill'}</Button> {/* red */}
    <Button>{!form.pending ? 'Send bill' : <Spinner />}</Button> {/* red */}
  </>
);
