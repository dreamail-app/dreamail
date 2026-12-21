import Foundation

/// Common given names (lowercase, accents kept), used to tell the first name
/// from the surname in a `rossi.anna@` style address. A short hand-written
/// list, Italian first; not a dataset. A name missing here only means the
/// first token of the address stays the first name. Words that are also common
/// surnames (Lee, Bruno, Rosa, James…) are left out on purpose: a wrong name is
/// worse than none.
enum GivenNames {
    static func contains(_ token: String) -> Bool { set.contains(token.lowercased()) }

    private static let set: Set<String> = Set(
        """
        alessandro alessandra alessia alessio alberto alberta alfredo alice alida amedeo amelia andrea angela angelo \
        anna annalisa annamaria antonella antonio arianna aurora barbara beatrice benedetta bianca camilla \
        carla carlo carmela carmine carolina caterina cecilia chiara cinzia claudia claudio clara cristian cristiana \
        cristina cristofano damiano daniela daniele danilo dario davide debora diana diego dino domenico donatella \
        edoardo elena eleonora elia elisa elisabetta emanuele emilia emiliano emma enrico enzo erica ernesto \
        eugenio eva fabiana fabio fabrizio federica federico filippo flavia flavio francesca francesco \
        gabriele gabriella gaetano gianluca gianni giacomo gino giada giorgia giorgio giovanna giovanni giuditta \
        giulia giuliana giuliano giulio giuseppe giuseppina gloria graziella greta guido ilaria irene isabella \
        jacopo laura lavinia leonardo letizia lia licia lidia lina lisa livia lorella lorenza lorenzo luca lucia \
        luciano lucrezia luigi luisa luna manuel manuela marcella marcello marco margherita maria mariangela \
        marina mario marta martina massimiliano massimo matilde matteo maurizio mauro michela michele milena \
        mirko monica nadia natalia nicola nicoletta nicolo nicolò noemi olga paola paolo patrizia patrizio pietro \
        raffaele raffaella renata renato riccardo rita roberta roberto rosalia rosanna rosario rossella \
        sabrina salvatore samanta samuele sandra sara sebastiano serena sergio silvana silvia silvio simona \
        simone sofia sonia stefania stefano susanna tania teresa tiziana tiziano tommaso ugo umberto valentina \
        valeria valerio vanessa veronica vincenzo viola virginia vito vittoria vittorio viviana \
        zaira zeno
        adrian aidan alan albert alex alexander alexandra alice alicia amanda amber amy andrew angela \
        anthony barbara benjamin beth betty bill bob brandon brian brittany caleb carl carol caroline \
        catherine charles charlotte chris christian christina christopher claire daniel david deborah \
        diana donald donna dorothy dylan edward elizabeth emily emma eric ethan evelyn frank \
        helen isaac isabel jack jacob jane \
        janet jason jeff jeffrey jennifer jenny jeremy jessica jim joan joe john jonathan joseph joshua \
        judith julia julie justin karen kate katherine kathleen kevin larry laura leo linda \
        lisa lucas lucy luke margaret marie martha mary matthew megan melissa michael michelle nancy \
        natalie nathan neil nicholas nicole noah olivia oliver pamela patricia patrick peter philip rachel \
        ralph rebecca richard robert ronald samantha samuel sandra sarah sean sharon \
        sophie stephanie stephen steve steven susan tammy timothy tom tony tyler victoria \
        william zoe
        adriana alejandro ana andres antoine arnaud benoit camille carlos carmen clara claude \
        cristobal diego eduardo elodie emilie enrique fernando francisco franz giselle heinrich \
        helena hugo ines isabelle jan javier jens jorge jose josé juan julien klaus lea \
        louis lukas luis manuel marc marcel maria marta mathieu miguel monique nathalie nicolas olivier \
        pablo patrice pedro pierre rafael raul ricardo rodrigo sebastian sergio sophia stefan thierry \
        ulrich urs vincent xavier yves
        """
        .split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\\" }).map(String.init))
}
