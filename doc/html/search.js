const filter = document.querySelector("#module-search");
if (filter) {
  const input = filter.querySelector("input");
  const count = filter.querySelector("#module-count");
  const rows = [...document.querySelectorAll("#module-list tbody tr")];
  const searchIndex = rows.map(row => (row.textContent + " " + row.dataset.exports).toLowerCase());
  function update() {
    const terms = input.value.trim().toLowerCase().split(/\s+/);
    let visible = 0;
    rows.forEach((row, index) => {
      row.hidden = !terms.every(term => searchIndex[index].includes(term));
      if (!row.hidden) visible++;
    });
    count.textContent = `${visible} of ${rows.length} modules`;
  }
  input.addEventListener("input", update);
  filter.hidden = false;
  update();
}
