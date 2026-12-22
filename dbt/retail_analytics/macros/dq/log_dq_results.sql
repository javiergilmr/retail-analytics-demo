{#
  Persist the results of every data test and unit test of a dbt invocation (docs/data-quality-design.md 4.3).
  Called from on-run-end in dbt_project.yml. Writes one row to ops.dq_run and one row per test to
  ops.dq_test_result. If the tables don't exist yet (sql/ops/02_dq_results.sql not applied), it logs a
  message and does nothing, so builds never fail because of the audit.
#}

{% macro dq_sql_literal(value) -%}
    {%- if value is none -%}null{%- else -%}'{{ (value | string) | replace("'", "''") }}'{%- endif -%}
{%- endmacro %}

{% macro dq_layer_of(unique_id) -%}
    {%- set name = unique_id.split('.')[-1] -%}
    {%- if unique_id.startswith('source.') -%}bronze
    {%- elif unique_id.startswith('seed.') or name.startswith('stg_') -%}silver
    {%- elif name.startswith('int_') -%}intermediate
    {%- elif name.startswith('dim_') or name.startswith('fct_') or name.startswith('mart_') or name.startswith('bridge_') -%}gold
    {%- elif name.startswith('dq_') -%}dq
    {%- else -%}unknown
    {%- endif -%}
{%- endmacro %}

{% macro dq_dimension_of(node) -%}
    {%- set generic = {
        'not_null': 'Completeness',
        'unique': 'Uniqueness',
        'unique_combination_of_columns': 'Uniqueness',
        'accepted_values': 'Validity',
        'accepted_range': 'Validity',
        'expression_is_true': 'Validity',
        'relationships': 'Integrity'
    } -%}
    {%- set tagged = {
        'dq_completeness': 'Completeness',
        'dq_consistency': 'Consistency',
        'dq_reconciliation': 'Reconciliation',
        'dq_integrity': 'Integrity',
        'dq_anomaly': 'Known anomalies'
    } -%}
    {%- if node.resource_type == 'unit_test' -%}Logic
    {%- elif node.test_metadata and node.test_metadata.name in generic -%}{{ generic[node.test_metadata.name] }}
    {%- else -%}
        {%- set ns = namespace(dim='Unclassified') -%}
        {%- for tag in node.tags if tag in tagged -%}{%- set ns.dim = tagged[tag] -%}{%- endfor -%}
        {{ ns.dim }}
    {%- endif -%}
{%- endmacro %}

{% macro log_dq_results(results) %}
    {% if not execute %}{{ return('') }}{% endif %}

    {% set tests = [] %}
    {% for r in results if r.node.resource_type in ('test', 'unit_test') %}
        {% do tests.append(r) %}
    {% endfor %}
    {% if tests | length == 0 %}{{ return('') }}{% endif %}

    {% set audit = adapter.get_relation(database=target.database, schema='ops', identifier='dq_test_result') %}
    {% if audit is none %}
        {{ log('DQ audit skipped: ops.dq_test_result does not exist (apply sql/ops/02_dq_results.sql).', info=true) }}
        {{ return('') }}
    {% endif %}

    {% set ranks = {'unknown': 0, 'bronze': 1, 'silver': 2, 'intermediate': 3, 'gold': 4, 'dq': 5} %}
    {% set counts = {'pass': 0, 'warn': 0, 'fail': 0, 'error': 0, 'skipped': 0} %}
    {% set rows = [] %}

    {% for r in tests %}
        {% set node = r.node %}
        {% set status = (r.status | string | lower).split('.')[-1] %}
        {% do counts.update({status: counts.get(status, 0) + 1}) %}

        {# layer: the highest layer among the nodes the test depends on #}
        {% set ns = namespace(layer='unknown', model=none) %}
        {% for dep in node.depends_on.nodes %}
            {% set dep_layer = dq_layer_of(dep) | trim %}
            {% if ranks[dep_layer] > ranks[ns.layer] %}
                {% set ns.layer = dep_layer %}
                {% if not dep.startswith('source.') %}{% set ns.model = dep.split('.')[-1] %}{% endif %}
            {% endif %}
        {% endfor %}
        {% if node.resource_type == 'unit_test' %}
            {# a unit test may have no inputs (e.g. dim_date): take the layer of the model it tests #}
            {# unique_id = unit_test.<project>.<model>.<test name> #}
            {% set ns.model = node.unique_id.split('.')[2] %}
            {% set ns.layer = dq_layer_of('model.x.' ~ ns.model) | trim %}
        {% elif node.attached_node %}
            {% set ns.model = node.attached_node.split('.')[-1] %}
        {% endif %}
        {% if ns.model is none %}
            {# source tests: record the first source table, e.g. bronze.coupon #}
            {% for dep in node.depends_on.nodes if dep.startswith('source.') and ns.model is none %}
                {% set ns.model = dep.split('.')[-2] ~ '.' ~ dep.split('.')[-1] %}
            {% endfor %}
        {% endif %}

        {% set test_type = 'unit' if node.resource_type == 'unit_test'
                           else (node.test_metadata.name if node.test_metadata else 'singular') %}
        {% set severity = (node.config.severity | lower) if node.resource_type == 'test' else 'error' %}

        {% do rows.append(
            "(" ~ dq_sql_literal(invocation_id) ~ "::uuid, "
            ~ dq_sql_literal(node.unique_id) ~ ", "
            ~ dq_sql_literal(node.name) ~ ", "
            ~ dq_sql_literal(test_type) ~ ", "
            ~ dq_sql_literal(dq_dimension_of(node) | trim) ~ ", "
            ~ dq_sql_literal(ns.layer) ~ ", "
            ~ dq_sql_literal(ns.model) ~ ", "
            ~ dq_sql_literal(node.column_name if node.resource_type == 'test' else none) ~ ", "
            ~ dq_sql_literal(severity) ~ ", "
            ~ dq_sql_literal(status) ~ ", "
            ~ (r.failures if r.failures is not none else 'null') ~ ", "
            ~ (r.execution_time | round(3)) ~ ", "
            ~ dq_sql_literal(r.message) ~ ")"
        ) %}
    {% endfor %}

    insert into ops.dq_run (
        invocation_id, command, target_name, started_at, finished_at,
        tests_total, tests_passed, tests_warned, tests_failed, tests_errored, tests_skipped
    ) values (
        {{ dq_sql_literal(invocation_id) }}::uuid,
        {{ dq_sql_literal(flags.WHICH) }},
        {{ dq_sql_literal(target.name) }},
        {{ dq_sql_literal(run_started_at.isoformat()) }}::timestamptz,
        greatest(now(), {{ dq_sql_literal(run_started_at.isoformat()) }}::timestamptz),
        {{ tests | length }},
        {{ counts['pass'] }}, {{ counts['warn'] }}, {{ counts['fail'] }}, {{ counts['error'] }}, {{ counts['skipped'] }}
    );

    insert into ops.dq_test_result (
        invocation_id, test_unique_id, test_name, test_type, dq_dimension, layer, model_name,
        column_name, severity, status, failures, execution_seconds, message
    ) values
    {{ rows | join(',\n    ') }};
{% endmacro %}
