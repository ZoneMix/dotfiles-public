import { Input } from '@acme/ui';

const field = 'rounded focus:ring-2'; // red
export const SIZES = {
  sm: 'h-8 focus-visible:outline-2', // red
};

export const Links = () => (
  <nav>
    <a className="underline outline-none" href="/runs">Runs</a> {/* red */}
    <a className="[&:focus-visible]:ring-2" href="/hosts">Hosts</a> {/* red */}
    <a className="has-[:focus-visible]:outline-2" href="/scope">Scope</a> {/* red */}
    <a className="data-focus-visible:ring-2" href="/bills">Bills</a> {/* red */}
    <a style={{ outline: 'none' }} href="/teams">Teams</a> {/* red */}
    <h1 tabIndex={-1} className="outline-none focus-visible:ring-2">Runs</h1> {/* red */}
    <Input className={field} />
  </nav>
);
