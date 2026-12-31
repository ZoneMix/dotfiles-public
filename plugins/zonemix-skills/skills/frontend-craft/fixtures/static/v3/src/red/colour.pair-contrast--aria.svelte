<script>
  let { on, toggle } = $props();
</script>

<button class="bg-pair-card text-pair-subtle underline aria-pressed:bg-pair-hover"
        aria-pressed={on}
        onclick={toggle}>
  live
</button>
