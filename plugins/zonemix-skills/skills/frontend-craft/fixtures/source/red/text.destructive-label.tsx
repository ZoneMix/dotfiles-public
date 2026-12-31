import { AlertDialog, Button, TrashIcon } from '@acme/ui';

export const Danger = () => (
  <>
    <Button>Delete</Button> {/* red */}
    <Button><TrashIcon /> Remove</Button> {/* red */}
    <Button aria-label="Revoke"><TrashIcon /></Button> {/* red */}
    <Button variant="destructive">{'Yes'}</Button> {/* red */}
    <AlertDialog.Action color="danger">OK</AlertDialog.Action> {/* red */}
  </>
);
