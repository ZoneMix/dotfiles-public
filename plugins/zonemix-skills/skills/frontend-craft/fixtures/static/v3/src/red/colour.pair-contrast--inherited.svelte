<script>
  let { rows, selected } = $props();
</script>

<table class="bg-pair-card">
  <tbody>
    {#each rows as row}
      <tr class={row.id === selected ? 'bg-pair-hover' : ''} aria-selected={row.id === selected}>
        <td>{row.name}</td>
        <td class="text-pair-danger">{row.errors}</td>
      </tr>
    {/each}
  </tbody>
</table>
