# frozen_string_literal: true

module RuboCop
  module Cop
    module Gp
      # This cop checks for `||` / `&&` chains whose operands call methods on the
      # same receiver, and suggests evaluating the receiver once with `then`.
      #
      # An operand is a method call on the receiver (`a.b.x?`, `a.b&.x?`,
      # `a.b.role?(:admin)`, `a.b[:x]`), a comparison with exactly one chain in
      # it (`a.b == 1`, `1 == a.b`, `-a.b > 0`, `1 + a.b < 10`, `a.b =~ /x/`), or
      # a boolean expression built only from those with `&&`, `||`, `!`, `not`
      # and parentheses (`!a.b.x?`, `(a.b.x? && a.b > 0)`).
      #
      # The repeated receiver is the longest prefix the operands' chains share:
      # `order.user` in `order.user.profile.complete? || order.user.admin?`. A run
      # of operands ends where the next one would shorten the prefix.
      #
      # Chains in a comparison are looked for on both sides, through parentheses,
      # unary operators and both sides of arithmetic. A comparison with two chains
      # (`a.b > x.y`, `a.b + x.y > 0`) is ambiguous and is left alone. A method
      # call has an explicit receiver, so chains in its arguments do not matter:
      # they are moved into the block as they are.
      #
      # Only receivers that are themselves a method call on something
      # (`a.b`, `@a.b`, `A.b(1)`, `a[1]`) are checked: for a bare variable or a
      # single call (`a.x? || a.y?`) there is nothing to gain.
      #
      # The block parameter is `it` when the target Ruby version is 3.4 or newer,
      # and `_1` otherwise. Inside a block that already uses `it` or numbered
      # parameters nothing is registered: one implicit parameter is enough, and
      # nested `_1` is a syntax error. An offense is not autocorrected when the
      # code moved into the block refers to a bare `it` (it would be captured by
      # the new block), or when the file defines a local `it`.
      #
      # The autocorrection is unsafe: the receiver is evaluated once instead of
      # once per call, which changes behavior if it has side effects.
      #
      # @example
      #
      #   # bad
      #   feedback.communication_type.repeat_call_type? || feedback.communication_type.ozon_confirm?
      #
      #   # good
      #   feedback.communication_type.then { it.repeat_call_type? || it.ozon_confirm? }
      #
      #   # bad
      #   order.user.admin? || (order.user.active? && !order.user.blocked?)
      #
      #   # good
      #   order.user.then { it.admin? || (it.active? && !it.blocked?) }
      #
      #   # bad
      #   order.user.role?(:admin) || order.user.role?(:manager)
      #
      #   # good
      #   order.user.then { it.role?(:admin) || it.role?(:manager) }
      #
      #   # bad
      #   order.state.code == 1 || order.state.code == 2
      #
      #   # good
      #   order.state.code.then { it == 1 || it == 2 }
      #
      #   # bad
      #   -order.total.amount < 0 || -order.total.amount > 10
      #
      #   # good
      #   order.total.amount.then { -it < 0 || -it > 10 }
      #
      #   # bad
      #   order.user.profile.complete? || order.user.admin?
      #
      #   # good
      #   order.user.then { it.profile.complete? || it.admin? }
      #
      #   # good - two chains in a comparison, nothing to choose from
      #   order.total > limit.max || order.total < limit.min
      #
      #   # good - already inside a block with `it`
      #   orders.select { it.user.admin? || it.user.manager? }
      #
      #   # good - the receiver is a plain variable
      #   user.admin? || user.manager?
      #
      class RepeatedReceiver < Base
        extend AutoCorrector

        MSG = "Evaluate the repeated receiver `%<receiver>s` once with `then`."

        UNARY_OPERATORS = %i[-@ +@ ~].to_set.freeze
        ARITHMETIC_OPERATORS = %i[+ - * / % **].to_set.freeze
        MATCH_OPERATORS = %i[=~ !~].to_set.freeze
        IMPLICIT_PARAM = /\A(it|_[1-9])\z/

        def on_new_investigation
          super
          @covered = {}.compare_by_identity
        end

        def on_or(node)
          check(node)
        end

        def on_and(node)
          check(node)
        end

        private

        def check(node)
          # Only the top of a chain: `a || b || c` is `(or (or a b) c)`.
          return if node.parent&.type == node.type
          # Already part of an outer offense.
          return if @covered.key?(node)
          return if inside_implicit_param_block?(node)

          operands = flatten(node, node.type).map { |operand| [operand, operand_chains(operand)] }

          each_run(operands) do |run, prefix|
            register(run, prefix)
          end
        end

        def flatten(node, type)
          return [node] unless node.type == type

          node.children.flat_map { |child| flatten(child, type) }
        end

        # Yields every run of two or more consecutive operands whose chains share
        # a prefix, with that prefix. `||` and `&&` are associative, so a run in
        # the middle of a chain can be wrapped on its own.
        #
        # A run takes the longest shared prefix, and ends where the next operand
        # would shorten it: `x.a.p? || x.a.q? || x.b.r?` wraps `x.a` around the
        # first two operands rather than `x` around all three.
        def each_run(operands)
          run = []
          prefix = nil

          operands.each do |operand, chains|
            extended = chains && run.any? && common_prefix(run.flat_map(&:last) + chains)

            if extended && (run.one? || extended == prefix)
              run << [operand, chains]
              prefix = extended
            else
              yield run, prefix if run.size > 1
              prefix = chains && common_prefix(chains)
              run = prefix ? [[operand, chains]] : []
            end
          end

          yield run, prefix if run.size > 1
        end

        # The longest chain prefix every chain starts with: `a.b` for `a.b.c`
        # and `a.b.d`. Prefixes are chains too, so a bare `a` never qualifies.
        def common_prefix(chains)
          prefixes(chains.first).find do |prefix|
            chains.all? { |chain| prefixes(chain).any?(prefix) }
          end
        end

        # `a.b.c`, `a.b` for `a.b.c`, longest first.
        def prefixes(chain)
          found = []
          while chain && chain?(chain)
            found << chain
            chain = chain.receiver
          end
          found
        end

        # The chains the operand is built on, or nil when the operand is
        # anything else.
        def operand_chains(node)
          if node.begin_type? && node.children.one?
            operand_chains(node.children.first)
          elsif node.and_type? || node.or_type?
            left, right = node.children.map { |child| operand_chains(child) }
            left + right if left && right
          elsif negation?(node)
            operand_chains(node.receiver)
          elsif call_on_chain?(node)
            [node.receiver]
          elsif comparison?(node)
            found = side_chains(node.receiver) + side_chains(node.first_argument)
            found if found.one?
          end
        end

        # `!x` and `not x`.
        def negation?(node)
          node.send_type? && node.method?(:!) && !node.arguments? && node.receiver
        end

        # `a.b.x?`, `a.b&.x?(1)`, `a.b[:x]`.
        def call_on_chain?(node)
          return false unless node.call_type?
          return false if !node.dot? && !node.safe_navigation? && !node.method?(:[])
          return false if node.assignment_method?

          chain?(node.receiver)
        end

        def comparison?(node)
          node.send_type? &&
            (node.comparison_method? || MATCH_OPERATORS.include?(node.method_name)) &&
            node.arguments.one?
        end

        # The chains in one side of a comparison, looking through parentheses,
        # unary operators and both sides of arithmetic: `a.b` in `a.b`, `-a.b`,
        # `a.b + 1`, `1 + a.b`, `(a.b + 1) * 2`. Chains inside other expressions,
        # such as call arguments, are not looked for.
        def side_chains(node)
          if chain?(node)
            [node]
          elsif node.begin_type? && node.children.one?
            side_chains(node.children.first)
          elsif unary_operation?(node)
            side_chains(node.receiver)
          elsif arithmetic?(node)
            side_chains(node.receiver) + side_chains(node.first_argument)
          else
            []
          end
        end

        def unary_operation?(node)
          node.send_type? && UNARY_OPERATORS.include?(node.method_name) && !node.arguments? && node.receiver
        end

        def arithmetic?(node)
          node.send_type? && ARITHMETIC_OPERATORS.include?(node.method_name) && node.arguments.one?
        end

        # A method call on something that can take `.then` without parentheses:
        # `a.b`, `a&.b`, `a[1]`, but not `-a.b` or `a.b + 1`.
        def chain?(node)
          return false unless node.call_type?
          return false if node.receiver.nil?

          node.dot? || node.safe_navigation? || node.method?(:[])
        end

        def register(run, prefix)
          operands = run.map(&:first)
          repeats = run.flat_map(&:last).map { |chain| prefixes(chain).find { |candidate| candidate == prefix } }
          range = operands.first.source_range.join(operands.last.source_range)

          operands.each { |operand| cover(operand) }

          add_offense(range, message: format(MSG, receiver: prefix.source)) do |corrector|
            next unless correctable_run?(operands, repeats)

            corrector.replace(range, correction(repeats, range, prefix))
          end
        end

        def cover(operand)
          operand.each_node(:and, :or) { |node| @covered[node] = true }
        end

        # Keeps the original text around the repeated expression (operators,
        # arguments, parentheses, negations, line breaks) and only swaps each
        # occurrence for the block parameter.
        def correction(repeats, range, repeated)
          body = +""
          cursor = range.begin_pos

          repeats.sort_by { |repeat| repeat.source_range.begin_pos }.each do |repeat|
            body << source_between(cursor, repeat.source_range.begin_pos) << param
            cursor = repeat.source_range.end_pos
          end
          body << source_between(cursor, range.end_pos)

          "#{repeated.source}.then { #{body} }"
        end

        def source_between(begin_pos, end_pos)
          processed_source.buffer.source[begin_pos...end_pos]
        end

        def param
          target_ruby_version >= 3.4 ? "it" : "_1"
        end

        # Prism parses a block with `it` as `itblock`, the `parser` gem as a plain
        # block without arguments that refers to `(send nil :it)`.
        def inside_implicit_param_block?(node)
          node.each_ancestor(:block, :numblock, :itblock).any? do |block|
            next true unless block.block_type?

            target_ruby_version >= 3.4 && block.arguments.empty? && block.body && bare_it_in?(block.body)
          end
        end

        def bare_it_in?(node)
          node.each_node(:send).any? { |send| bare_it?(send) }
        end

        def bare_it?(node)
          node.receiver.nil? && node.method?(:it) && !node.arguments?
        end

        def correctable_run?(operands, repeats)
          return false if param == "it" && local_it?

          # Identity: occurrences of the repeated expression are all `==`.
          moved = {}.compare_by_identity
          repeats.each { |repeat| moved[repeat] = true }
          operands.none? { |operand| kept_block_param_reference?(operand, moved) }
        end

        # `it` and `_1`..`_9` left inside the new block would be captured by it.
        # Those inside the repeated expression stay outside the block and are fine,
        # and so are those bound by a parameterless block inside the operand
        # (`foo.map { it }`). Outside such a block they are bare method calls.
        # Prism parses them as `(lvar :it)` or `(send nil :it)`, the `parser` gem
        # as `(send nil :it)`; a bare `_1` outside a block is `(send nil :_1)`.
        def kept_block_param_reference?(operand, moved)
          operand.each_node(:lvar, :send).any? do |ref|
            next false if moved.key?(ref) || ref.each_ancestor.any? { |ancestor| moved.key?(ancestor) }

            block_param_reference?(ref) && !bound_inside?(ref, operand)
          end
        end

        def block_param_reference?(ref)
          name =
            if ref.lvar_type?
              ref.children.first
            elsif ref.receiver.nil? && !ref.arguments?
              ref.method_name
            end

          name&.match?(IMPLICIT_PARAM)
        end

        # The innermost block around the reference is inside the operand and has
        # no ordinary parameters, so the reference is its own implicit parameter.
        # With ordinary parameters `it` there is a method call, and nesting it in
        # the new block is a syntax error.
        def bound_inside?(ref, operand)
          block = ref.each_ancestor.take_while { |ancestor| !ancestor.equal?(operand) }.find(&:any_block_type?)

          block && (!block.block_type? || block.arguments.empty?)
        end

        def local_it?
          processed_source.ast.each_node.any? do |node|
            (node.lvasgn_type? || node.argument_type?) && node.children.first == :it
          end
        end
      end
    end
  end
end
