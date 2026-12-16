class BacktestJobExecutor:
    DEFAULT_LOG_FORMAT: ClassVar[str] = (
        "%(asctime)s - %(name)s - %(levelname)s - %(backtest_config)s - %(message)s"
    )
    EVALUATION_CONFIG_KEY: ClassVar[str] = "test_config"
    EVALUATION_LOG_FILE_KEY: ClassVar[str] = "evaluation_log_file"

    def __init__(self, max_diff_log_lines: int = 50):
        self.max_diff_log_lines = max_diff_log_lines
        self.retries = 3

    def run(self, job):
        for attempt in range(self.retries):
            try:
                return self._execute(job)
            except TimeoutError:
                continue
        raise RuntimeError("job failed")
