require 'datadog/tracing/metadata/ext'
require 'datadog/tracing/sampling/ext'

module OpenCensus
  module Trace
    module Exporters
      class Datadog
        # Converts OpenCensus spans to Datadog APM format.
        class Converter

          DATADOG_MAX_TRACE_ID = 0xffff_ffff_ffff_ffff

          DATADOG_SPAN_TYPE_KEY = 'span.type'.freeze
          DATADOG_SERVICE_NAME_KEY = 'service.name'.freeze
          DATADOG_RESOURCE_NAME_KEY = 'resource.name'.freeze
          DATADOG_SAMPLING_PRIORITY_KEY = ::Datadog::Tracing::Metadata::Ext::Distributed::TAG_SAMPLING_PRIORITY

          STATUS_DESCRIPTION_KEY = 'opencensus.status_description'.freeze

          CANONICAL_CODES = [
            'ok',
            'cancelled',
            'unknown',
            'invalid_argument',
            'deadline_exceeded',
            'not_found',
            'already_exists',
            'permission_denied',
            'resource_exhausted',
            'failed_precondition',
            'aborted',
            'out_of_range',
            'unimplemented',
            'internal',
            'unavailable',
            'data_loss',
            'unauthenticated'
          ]

          # @param service [String] Datadog service name
          def initialize(service)
            @service = service
          end

          # @param span [OpenCensus::Trace::Span] OpenCensus span
          # @return [Hash] Datadog span hash
          def convert_span(span)
            dd_span = {
              span_id: span.span_id.to_i(16),
              parent_id: span.parent_span_id.to_i(16),
              trace_id: (span.trace_id.to_i(16) & DATADOG_MAX_TRACE_ID),
              name: span.name.to_s,
              service: @service,
              resource: span.name.to_s,
              type: span_type(span.kind),
              meta: {},
              metrics: {},
              error: 0,
              start: (span.start_time.to_f * 1e9).to_i,
              duration: ((span.end_time.to_f - span.start_time.to_f) * 1e9).to_i,
            }

            dd_span[:metrics][DATADOG_SAMPLING_PRIORITY_KEY] = ::Datadog::Tracing::Sampling::Ext::Priority::AUTO_KEEP

            convert_status(dd_span, span.status, span.attributes['http.status_code'])

            span.attributes.each do |k, v|
              case v
              when Integer
                if k == DATADOG_SAMPLING_PRIORITY_KEY
                  dd_span[:metrics][DATADOG_SAMPLING_PRIORITY_KEY] = v
                else
                  dd_span[:metrics][k] = v
                end
              when ::OpenCensus::Trace::TruncatableString
                case k
                when DATADOG_SPAN_TYPE_KEY
                  dd_span[:type] = v.to_s
                when DATADOG_SERVICE_NAME_KEY
                  dd_span[:service] = v.to_s
                when DATADOG_RESOURCE_NAME_KEY
                  dd_span[:resource] = v.to_s
                else
                  dd_span[:meta][k] = v.to_s
                end
              else
                dd_span[:meta][k] = v.to_s
              end
            end

            dd_span
          end

          # @param dd_span [Hash] Datadog span hash to modify
          # @param status [OpenCensus::Trace::Status, nil] OpenCensus status
          # @param http_status [Integer, nil] value of the `http.status_code` attribute.
          #   HTTP 4xx is a client error, so it is not flagged as error (same as datadog gem's default for server spans).
          # @return [void]
          def convert_status(dd_span, status, http_status = nil)
            status_key = STATUS_DESCRIPTION_KEY
            return if status.nil?
            if status.code != 0 && !(400..499).cover?(http_status) then
              status_key = ::Datadog::Tracing::Metadata::Ext::Errors::TAG_MSG
              dd_span[:error] = 1
              code = status.code.to_i
              return if code < 0 || code >= CANONICAL_CODES.length
              dd_span[:meta][status_key] = CANONICAL_CODES[code]
            end
            dd_span[:meta][status_key] = status.message.to_s unless status.message.empty?
            return
          end

          # @param kind [Symbol] OpenCensus::Trace::Span kind constant
          # @return [String] Datadog span type ('server', 'client', or '')
          def span_type(kind)
            case kind
            when OpenCensus::Trace::Span::SERVER
              'server'
            when OpenCensus::Trace::Span::CLIENT
              'client'
            else
              ''
            end
          end
        end
      end
    end
  end
end
