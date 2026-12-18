FROM debian:bookworm-slim
COPY report.sh /usr/local/bin/report
RUN chmod 0755 /usr/local/bin/report
CMD ["sleep", "infinity"]
