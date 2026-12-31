import React, { memo } from 'react';

export const HostFilters = memo(function () {
  const [query, setQuery] = React.useState(''); // red
  return <p onClick={() => setQuery('web')}>{query}</p>;
});
