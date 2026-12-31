<script>
  let { rows, selected } = $props();
</script>

<table>
  <tbody>
    {#each rows as row}
      <tr class={row.id === selected ? 'bg-pair-hover' : 'bg-pair-card'} aria-selected={row.id === selected}>
        <td class={row.id === selected ? 'text-pair-ink font-semibold' : 'text-pair-subtle'}>{row.name}</td>
      </tr>
    {/each}
  </tbody>
</table>
