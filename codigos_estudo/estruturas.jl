# estruturas.jl
#
# Uso (em main_csv.jl):
#     include("estruturas.jl")
#     using .Parametros
#
# `Base.@kwdef` faz o construtor aceitar campos POR NOME:
#     ParametrosSolver3(P = ..., U = ..., ...)
# Antes, com 29 campos posicionais, a ordem da struct, a ordem da chamada em entrada.jl
# e a ordem da assinatura do solver eram três ordens diferentes -> valores trocados
# silenciosamente. Por nome, isso não acontece (e campo faltando dá erro claro).

module Parametros

export ParametrosSolver1, ParametrosSolver2, ParametrosSolver3

# Solver 1 e Solver 2 usam exatamente os mesmos dados.
# A ordem dos campos é a mesma da assinatura de resolucao_modelo(...) deles.
Base.@kwdef struct ParametrosSolver1
    P::Vector{Int}
    U::Vector{Int}
    G::Vector{Int}
    S::Vector{Int}
    D::Vector{Int}
    H::Vector{Int}
    T::Vector{Int}
    Gt::Vector{Vector{Int}}
    Hd::Vector{Vector{Int}}
    Hdt::Matrix{Vector{Int}}
    Up::Vector{Vector{Int}}
    Ug::Vector{Vector{Int}}
    Ut::Vector{Vector{Int}}
    Su::Vector{Vector{Int}}
    Lmax::Int
    Nt::Vector{Int}
    hld::Vector{Int}
    hfd1::Vector{Int}
    Vu::Vector{Int}
    Qs::Vector{Int}
    Hu::Vector{Int}
end

const ParametrosSolver2 = ParametrosSolver1

# Solver 3: dados de entrada + tudo que o pre_process.jl gera.
Base.@kwdef struct ParametrosSolver3
    # conjuntos
    P::Vector{Int}
    U::Vector{Int}
    G::Vector{Int}
    S::Vector{Int}
    L::Vector{Int}
    D::Vector{Int}
    H::Vector{Int}
    T::Vector{Int}

    # dados de entrada
    Up::Vector{Vector{Int}}
    Ug::Vector{Vector{Int}}
    Ut::Vector{Vector{Int}}
    Hd::Vector{Vector{Int}}
    Hdt::Matrix{Vector{Int}}
    Su::Vector{Vector{Int}}
    Lmax::Int
    Nt::Vector{Int}
    Vu::Vector{Int}
    Hu::Vector{Int}
    Qs::Vector{Int}

    # derivados (pre_process.jl)
    tu::Vector{Int}
    Sl::Vector{Vector{Int}}
    Ru::Vector{Vector{Vector{Int}}}
    J::Dict{NTuple{4,Int},Vector{Int}}
    W::Dict{NTuple{5,Int},UnitRange{Int}}
    Cobre::Dict{Tuple{Int,Int},Vector{NTuple{4,Int}}}
    Cus::Matrix{Int}
    Bul::Matrix{Int}
    Ir::Vector{Tuple{Int,Int}}
    Aup::Matrix{Int}
    Aug::Matrix{Int}
end

end # module
