import { Button, DropdownMenuItem, Menu } from '@acme/ui';

export const Actions = () => (
  <>
    <DropdownMenuItem>Delete</DropdownMenuItem> {/* red */}
    <Menu.Item>Remove</Menu.Item> {/* red */}
    <div role="menuitem">Revoke</div> {/* red */}
    <Button label="Delete" /> {/* red */}
  </>
);
