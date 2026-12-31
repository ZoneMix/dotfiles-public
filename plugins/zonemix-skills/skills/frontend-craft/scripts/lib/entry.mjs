// Whether a module is the script node started, so a script that is also imported runs main only when run.
// It compares real paths, since node gives import.meta.url the real path while process.argv[1] keeps a symlink.
import { realpathSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

export function isEntry(moduleUrl) {
  if (!process.argv[1]) return false;
  try {
    return realpathSync(process.argv[1]) === realpathSync(fileURLToPath(moduleUrl));
  } catch {
    return false;
  }
}
