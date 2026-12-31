import { Button, PauseIcon, PlayIcon, Spinner } from '@acme/ui';

export const Save = ({ isSaving, paused }: { isSaving: boolean; paused: boolean }) => (
  <>
    <Button aria-busy={isSaving}>{isSaving ? <Spinner /> : null} Save bill</Button>
    <Button>{isSaving ? <><Spinner /> Send bill</> : 'Send bill'}</Button>
    <Button>{paused ? 'Resume scan' : 'Pause scan'}</Button>
    <Button>{paused ? <PlayIcon /> : <PauseIcon />} Scan</Button>
    <p>{isSaving ? 'Saving' : 'Saved'}</p>
  </>
);
