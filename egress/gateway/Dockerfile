FROM alpine:3.20

RUN apk add --no-cache squid
COPY squid.conf.tmpl /etc/squid/squid.conf.tmpl
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

EXPOSE 3128
USER squid

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
