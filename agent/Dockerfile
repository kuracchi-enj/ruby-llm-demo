FROM public.ecr.aws/docker/library/ruby:3.4

ENV APP_HOME=/app
ENV BUNDLE_WITHOUT=test
ENV PORT=8080
ENV RACK_ENV=production

WORKDIR ${APP_HOME}

COPY Gemfile ./
RUN bundle install

COPY config.ru ./
COPY ruby_llm_agent ./ruby_llm_agent

EXPOSE 8080

CMD ["bundle", "exec", "rackup", "--host", "0.0.0.0", "--port", "8080", "config.ru"]
