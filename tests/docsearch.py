"""Crawl the published site without sending records to Algolia."""

import runpy
from unittest.mock import patch

with patch("algoliasearch.algoliasearch.Client", autospec=True) as client:
    runpy.run_module("src.index", run_name="__main__")
    client.return_value.move_index.assert_called_once()
    batches = client.return_value.init_index.return_value.add_objects.call_args_list
    languages = {record["lang"] for batch in batches for record in batch.args[0]}
    assert {"ru-RU", "en-US"} <= languages, languages
