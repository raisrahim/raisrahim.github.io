require "rouge"

module Rouge
  module Lexers
    class CEL < Rouge::RegexLexer
      title "CEL"
      desc "Common Expression Language"
      tag "cel"
      filenames "*.cel"
      mimetypes "text/x-cel"

      state :root do
        rule(/\s+/, Text)
        rule(%r{//.*?$}, Comment::Single)
        rule(/"(?:\\.|[^"])*"/, Literal::String::Double)
        rule(/'(?:\\.|[^'])*'/, Literal::String::Single)
        rule(/\b(?:true|false|null)\b/, Keyword::Constant)
        rule(/\b(?:in|matches|size)\b/, Keyword)
        rule(/&&|\|\||==|!=|<=|>=|[+\-*\/%!?<>=]/, Operator)
        rule(/[().,\[\]{}:]/, Punctuation)
        rule(/\b\d+(?:\.\d+)?(?:[Ee][+-]?\d+)?\b/, Literal::Number)
        rule(/\b[a-zA-Z_]\w*(?=\s*\()/, Name::Function)
        rule(/[a-zA-Z_][\w.]*/, Name::Variable)
      end
    end
  end
end
