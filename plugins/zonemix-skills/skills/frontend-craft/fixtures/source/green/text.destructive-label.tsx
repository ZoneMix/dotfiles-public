import { AlertDialog, Button, TrashIcon } from '@acme/ui';

export const Danger = ({ verb }: { verb: string }) => (
  <>
    <Button>Delete project</Button>
    <Button aria-label="Remove Ana from the team"><TrashIcon /> Remove</Button>
    <Button>{verb}</Button>
    <Button>Cancel</Button>
    <AlertDialog.Action color="danger">Revoke key</AlertDialog.Action>
    <h2>Delete</h2>
  </>
);
