import type { ReactNode } from 'react';
import { Button, Icon, Spinner } from '@acme/ui';

type Props = { loading: boolean; icon?: ReactNode; isCreating: boolean; isUpdating: boolean; status: string; label: string };

export const Bill = ({ loading, icon, isCreating, isUpdating, status, label }: Props) => (
  <>
    <Button>{loading ? <Spinner /> : icon} Save bill</Button>
    <Button>{loading ? <Spinner /> : undefined} Save bill</Button>
    <Button>{loading ? <Spinner /> : icon ?? null} Save bill</Button>
    <Button>{loading ? <Spinner /> : <Icon name="save" />} Save bill</Button>
    <Button><span>{loading ? <Spinner /> : '+'}</span> Add bill</Button>
    <Button>{loading ? <><Spinner /><span className="sr-only">Saving</span></> : null} Save bill</Button>
    <Button>{isCreating ? 'Create bill' : 'Save changes'}</Button>
    <Button>{isUpdating ? 'Update billing' : 'Add billing'}</Button>
    <Button>{status === 'paid' ? 'Reopen bill' : 'Close bill'}</Button>
    <Button>{loading ? label : 'Send bill'}</Button>
    <Button>{loading ? 'Stop' : 'Send bill'}</Button>
  </>
);
