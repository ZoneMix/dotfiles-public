import { Button, DropdownMenuItem, NavigationMenuItem, RadioButton, ToggleButton } from '@acme/ui';

export const Actions = () => (
  <>
    <RadioButton>Delete</RadioButton>
    <ToggleButton>Terminate</ToggleButton>
    <DropdownMenuItem>Delete bill</DropdownMenuItem>
    <DropdownMenuItem>Rename</DropdownMenuItem>
    <NavigationMenuItem>Submit</NavigationMenuItem>
    <Button label="Delete bill" />
  </>
);
