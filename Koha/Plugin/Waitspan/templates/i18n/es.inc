[%# SPDX-License-Identifier: GPL-3.0-or-later %]
[%# Draft: not yet reviewed by a native speaker. %]
[% txt = {
    page_title => 'Configuración de Waitspan',
    saved => 'La configuración se ha guardado y ya está en vigor.',
    not_saved => 'No se ha guardado nada. El número de casos anteriores debe estar entre estos límites:',
    where => 'Dónde ven los usuarios la estimación',
    show_record => 'Página del registro',
    show_form => 'Página para hacer una reserva',
    show_holds => 'Reservas propias del usuario',
    queue => 'Cola oculta',
    show_hidden_queue => 'Mostrar la estimación aunque la cola esté oculta',
    queue_hint => 'Se aplica cuando la preferencia del sistema OPACShowHoldQueueDetails no muestra nada. Los usuarios nunca ven aquí la longitud de la cola, pero una espera larga les permite suponer que es larga.',
    data => 'Datos',
    min_cases => 'Casos anteriores necesarios',
    min_cases_hint => 'Para cada paso (préstamo, devolución, estante de reservas) y tipo de ítem, del último año. Con menos casos, los usuarios no ven ninguna estimación. Un número mayor da menos estimaciones, pero más estables.',
    itemtypes => 'Tipos de ítem sin estimación',
    itemtypes_hint => 'Marque los tipos para los que los usuarios no deben ver una estimación.',
    save => 'Guardar',
    language => 'Idioma de esta página',
    change_language => 'Cambiar idioma',
} %]
